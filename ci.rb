#!/usr/bin/env ruby

require "bundler"
require "fileutils"
require "open3"
require "open-uri"
require "tmpdir"

class Qemu
  # Version of QEMU to bundle
  VERSION = "11.1.3"

  # Interface to access which firmware to bundle for each QEMU architecture
  class Architecture
    def initialize(qemu)
      @qemu = qemu
    end

    def name
      self.class.name.split("::").last.downcase
    end

    def qemu_name
      "qemu-system-#{name}"
    end

    def bundle
      qemu_target_dir = File.join(architecture_directory, "bin")

      FileUtils.mkdir_p qemu_target_dir
      FileUtils.mkdir_p firmware_target_directory
      bundle_uefi
      FileUtils.cp File.join("qemu", "build", qemu_name), File.join(qemu_target_dir, "qemu")
      bundle_firmware
      execute "tar", "-C", architecture_directory, "-c", "-f", "#{qemu_name}-#{ci_runner.os_name}.tar", ".",
        env: { COPYFILE_DISABLE: 1 }
    end

    def firmware_target_directory
      File.join(architecture_directory, "share", "qemu")
    end

    def firmware_source_directory
      @firmware_source_directory ||= File.join("qemu", "pc-bios")
    end

    # Hook for firmware that does not ship with QEMU's own `pc-bios`
    # directory. Most architectures have none.
    def bundle_uefi = nil

    private

    attr_reader :qemu

    def ci_runner
      qemu.ci_runner
    end

    def target_directory
      qemu.target_directory
    end

    def architecture_directory
      File.join(target_directory, qemu_name)
    end

    def bundle_firmware
      firmware_paths = firmwares.map { File.join(firmware_source_directory, _1) }

      firmware_paths
        .map { _1 + ".bz2" }
        .filter { File.exist?(_1) }
        .each { unpack_bzip2(_1) }

      FileUtils.cp(firmware_paths, firmware_target_directory)
    end
  end

  class X86_64 < Architecture
    # qboot.rom is the firmware for the `microvm` machine type, and the only one
    # that can boot a PVH kernel there: QEMU hands the kernel to the firmware
    # through fw_cfg rather than entering it itself, and qboot is also what
    # leaves an MP table behind for a guest configured without ACPI. Given
    # bios-256k.bin instead, such a guest never starts and says nothing at all
    # about why.
    FIRMWARES = %w[
      bios-256k.bin
      efi-e1000.rom
      efi-virtio.rom
      kvmvapic.bin
      qboot.rom
      vgabios-stdvga.bin
    ].freeze

    private_constant :FIRMWARES

    def firmwares
      FIRMWARES
    end

    def bundle_uefi
      ci_runner.bundle_uefi(firmware_target_directory)
    end
  end

  class Arm64 < Architecture
    FIRMWARES = %w[
      efi-e1000.rom
      efi-virtio.rom
    ].freeze

    private_constant :FIRMWARES

    def name
      "aarch64"
    end

    def firmwares
      FIRMWARES
    end

    def bundle_uefi
      unpack_uefi
      FileUtils.mkdir_p firmware_target_directory
      FileUtils.cp(uefi_source_path, uefi_target_path)

      File.open(uefi_target_path, File::RDWR) do |file|
        file.truncate(file.read.bytes.rindex { _1 != 0 })
      end
    end

    private

    def uefi_target_path
      @uefi_target_path ||= File.join(firmware_target_directory, "uefi.fd")
    end

    def uefi_source_path
      @uefi_source_path ||= File.join(firmware_source_directory, "edk2-aarch64-code.fd")
    end

    def unpack_uefi
      archive = uefi_source_path + ".bz2"
      return unless File.exist?(archive)

      FileUtils.rm_f uefi_source_path
      unpack_bzip2 archive
    end
  end

  class Riscv64 < Architecture
    # opensbi-*.bin is QEMU's default RISC-V -bios; it is loaded from the data
    # directory at runtime (not compiled in), so it must be bundled alongside
    # the binary like the other architectures' BIOS/UEFI files.
    FIRMWARES = %w[
      efi-virtio.rom
      opensbi-riscv64-generic-fw_dynamic.bin
    ].freeze

    private_constant :FIRMWARES

    # U-Boot (S-mode) for qemu-riscv64, taken from the Ubuntu u-boot-qemu
    # package. RISC-V boots via QEMU's built-in OpenSBI plus U-Boot (loaded
    # with -kernel), which EFI-boots the disk image and forwards the device
    # tree to the FreeBSD loader. Pinned because superseded versions are
    # removed from the pool; bump when the build can no longer fetch it.
    UBOOT_DEB_URL =
      "http://security.ubuntu.com/ubuntu/pool/main/u/u-boot/" \
      "u-boot-qemu_2025.10-0ubuntu0.24.04.4_all.deb"

    private_constant :UBOOT_DEB_URL

    UBOOT_SOURCE_PATH = "usr/lib/u-boot/qemu-riscv64_smode/u-boot.bin"

    private_constant :UBOOT_SOURCE_PATH

    def firmwares = FIRMWARES

    # The .deb is an `ar` archive whose data member is zstd-compressed; bsdtar
    # reads it on both macOS (built-in) and Alpine (libarchive-tools).
    def bundle_uefi
      Dir.mktmpdir do |dir|
        download_file(UBOOT_DEB_URL, File.join(dir, "u-boot-qemu.deb"))

        Dir.chdir(dir) do
          execute "ar", "x", "u-boot-qemu.deb"
          execute "bsdtar", "-xf", "data.tar.zst", UBOOT_SOURCE_PATH
        end

        FileUtils.cp(File.join(dir, UBOOT_SOURCE_PATH), uboot_target_path)
      end
    end

    private

    def uboot_target_path = File.join(firmware_target_directory, "u-boot.bin")
  end

  class Sparc64 < Architecture
    # OpenBIOS is QEMU's default firmware for the `sun4u` machine type. The
    # machine always has a PCI VGA adapter, so QEMU refuses to start without
    # its option ROM, even with `-display none`. Like the other architectures'
    # firmware both are loaded from the data directory at runtime.
    FIRMWARES = %w[
      openbios-sparc64
      vgabios-stdvga.bin
    ].freeze

    private_constant :FIRMWARES

    def firmwares = FIRMWARES
  end

  ARCHITECTURES = [X86_64, Arm64, Riscv64, Sparc64].freeze

  private_constant :ARCHITECTURES

  # Fixes carried on top of the QEMU release, applied to the extracted source
  # before it is built. Each patch explains in its header what it fixes and
  # where it comes from.
  class Patches
    DIRECTORY = File.join(__dir__, "patches", "qemu")

    private_constant :DIRECTORY

    def initialize(source_directory, directory: DIRECTORY)
      @source_directory = source_directory
      @directory = directory
    end

    def apply = paths.each { apply_patch(_1) }

    private

    attr_reader :source_directory
    attr_reader :directory

    def paths = Dir.glob(File.join(directory, "*.patch")).sort

    # Refuses fuzz and already-applied patches, so a patch that no longer
    # matches the source fails the build instead of shipping unpatched code.
    def apply_patch(path)
      execute "patch", "-p1", "--forward", "--fuzz=0",
        "-d", source_directory, "-i", path
    end
  end

  attr_reader :ci_runner

  def initialize(ci_runner, patches: Patches.new("qemu"))
    @ci_runner = ci_runner
    @patches = patches
  end

  def target_directory
    "work/qemus"
  end

  def fetch
    execute "curl", "-O", "https://download.qemu.org/qemu-#{VERSION}.tar.xz"
    execute "xz -cd qemu-#{VERSION}.tar.xz | tar -xf -"
    FileUtils.rm_rf ["qemu", "qemu-#{VERSION}.tar.xz"]
    FileUtils.ln_s "qemu-#{VERSION}", "qemu"
    patches.apply
  end

  def build
    FileUtils.mkdir_p "qemu/build"
    libslirp.build

    Dir.chdir "qemu/build" do
      target_list = architectures.map { "#{_1.name}-softmmu" }.join(",")
      target_list_arg = "--target-list=" + target_list
      args = %w[
        --prefix=/tmp/cross-platform-actions
        --disable-auth-pam
        --disable-bochs
        --disable-bsd-user
        --disable-capstone
        --disable-cfi-debug
        --disable-curses
        --disable-debug-info
        --disable-debug-mutex
        --disable-dmg
        --disable-docs
        --disable-gcrypt
        --disable-gnutls
        --disable-gtk
        --disable-guest-agent
        --disable-guest-agent-msi
        --disable-libiscsi
        --disable-libssh
        --disable-libusb
        --disable-linux-user
        --disable-nettle
        --disable-parallels
        --disable-png
        --disable-qcow1
        --disable-qed
        --disable-replication
        --disable-sdl
        --disable-sdl-image
        --disable-smartcard
        --disable-snappy
        --disable-usb-redir
        --disable-user
        --disable-vde
        --disable-vdi
        --disable-vnc
        --disable-vvfat
        --disable-xen
        --disable-lzo
        --disable-zstd
        --enable-lto
        --enable-slirp
        --enable-tools
      ].append(target_list_arg)
       .concat(ci_runner.qemu_build_flags)

      make_targets = architectures.map(&:qemu_name).join(" ")
      execute "../configure", *args, env: { LDFLAGS: ldflags }
      execute "make -j#{Etc.nprocessors} qemu-img #{make_targets}"
      execute "ls", "-lh"
    end
  ensure
    libslirp.cleanup
  end

  def bundle
    FileUtils.mkdir_p target_directory
    architectures.each(&:bundle)
  end

  private

  attr_reader :patches

  def ldflags
    ci_runner.qemu_ldflags.concat(libslirp.ldflags).join(" ")
  end

  def libslirp
    ci_runner.host.libslirp
  end

  def architectures = @architectures ||= ARCHITECTURES.map { _1.new(self) }
end

class Drawterm
  COMMIT = "cf6a88fe6a256acc097245810f8d3b8a9f9ab977"

  private_constant :COMMIT

  URL = "https://git.9front.org/plan9front/drawterm/#{COMMIT}/snap.tar.gz"

  private_constant :URL

  DIRECTORY = "drawterm"

  private_constant :DIRECTORY

  ARCHIVE = "drawterm.tar.gz"

  private_constant :ARCHIVE

  def initialize(platform:)
    @platform = platform
  end

  def binary = File.join(DIRECTORY, "drawterm")

  def fetch
    FileUtils.rm_rf DIRECTORY
    download_file(URL, ARCHIVE)
    execute "tar", "-xf", ARCHIVE
    FileUtils.rm ARCHIVE
  end

  def build
    execute "make", "-C", DIRECTORY, "-j#{Etc.nprocessors}", *platform.make_variables
  end

  private

  attr_reader :platform
end

class CIRunner
  def run
    host.install_prerequisite
    drawterm.fetch
    drawterm.build
    qemu.fetch
    qemu.build
    bundle_resources
    qemu.bundle
  end

  def bundle_uefi(firmware_target_dir)
    host.bundle_uefi(firmware_target_dir)
  end

  def os_name
    host.name
  end

  def qemu_build_flags
    host.qemu.build_flags
  end

  def qemu_ldflags
    host.qemu.ldflags
  end

  def host
    @host ||= begin
      os = Gem::Platform.local.os
      host_map[os]&.new or raise "Unsupported operating system: #{os}"
    end
  end

  private

  def host_map
    {
      "darwin" => MacOS,
      "linux" => Linux
    }
  end

  def qemu
    @qemu ||= Qemu.new(self)
  end

  def drawterm = @drawterm ||= Drawterm.new(platform: host.drawterm)

  class Host
    def name
      self.class.name.split("::").last.downcase
    end
  end

  class MacOS < Host
    def qemu
      @qemu ||= Qemu.new
    end

    def libslirp
      @libslirp ||= Libslirp.new
    end

    def drawterm = @drawterm ||= Drawterm.new

    def bundle_uefi(firmware_target_dir)
      FileUtils.cp "OVMF.fd", File.join(firmware_target_dir, "uefi.fd")
    end

    def install_prerequisite
      ENV["MACOSX_DEPLOYMENT_TARGET"] ||= "13.0"
      return unless ENV.key?("CI")

      packages = %w[ninja glib meson libslirp gettext pcre2 dtc]
      execute "brew", "install", *packages, env: { HOMEBREW_NO_INSTALL_CLEANUP: true }

      FileUtils.remove(dynamic_library_paths_to_remove, force: true)
    end

    private

    def brew_prefix
      @brew_prefix ||= `brew --prefix`.strip
    end

    def dynamic_library_paths_to_remove
      @dynamic_library_paths_to_remove ||= %w[
        /dtc/lib/libfdt.1
        /gettext/lib/libintl.8
        /glib/lib/libgio-2.0.0
        /glib/lib/libglib-2.0.0
        /glib/lib/libgmodule-2.0.0
        /glib/lib/libgobject-2.0.0
        /libslirp/lib/libslirp.0
        /pixman/lib/libpixman-1.0
      ].map { File.join(brew_prefix, "opt", _1) + ".dylib" }
    end

    class Qemu
      def build_flags
        %W[
          --disable-pvg
          --enable-fdt=system
          --extra-cflags=-I#{brew_prefix}/opt/dtc/include
          --extra-ldflags=-L#{brew_prefix}/opt/dtc/lib
        ]
      end

      def ldflags
        @ldflags ||= [
          "-dead_strip",
          "-framework", "Foundation",
          "-framework", "Cocoa",
          '-lffi',
          "-liconv",
          "-lresolv",
          "#{brew_prefix}/opt/dtc/lib/libfdt.a",
          "#{brew_prefix}/opt/gettext/lib/libintl.a",
          "#{brew_prefix}/opt/glib/lib/libglib-2.0.a",
          "#{brew_prefix}/opt/glib/lib/libgio-2.0.a",
          "#{brew_prefix}/opt/glib/lib/libgmodule-2.0.a",
          "#{brew_prefix}/opt/glib/lib/libgobject-2.0.a",
          "#{brew_prefix}/lib/libpcre2-8.a",
          "#{brew_prefix}/lib/libslirp.a"
        ]
      end

      private

      def brew_prefix
        @brew_prefix ||= `brew --prefix`.strip
      end
    end

    private_constant :Qemu

    class Libslirp
      def build
      end

      def ldflags
        []
      end

      def cleanup
      end
    end

    private_constant :Libslirp

    class Drawterm
      def make_variables = %w[CONF=osx-cocoa]
    end

    private_constant :Drawterm
  end

  class Linux < Host
    def qemu
      @qemu ||= Qemu.new
    end

    def libslirp
      @libslirp ||= Libslirp.new
    end

    def drawterm = @drawterm ||= Drawterm.new

    def install_prerequisite
      return unless ENV.key?("CI")

      packages = %w[
        bash
        binutils
        curl
        g++
        gcc
        git
        glib-dev
        glib-static
        libarchive-tools
        libblkid
        libmount
        linux-headers
        make
        meson
        musl-dev
        ninja
        ovmf
        patch
        perl
        pkgconf
        python3
        xz
        zlib-static
      ]

      execute "apk", "add", "--no-cache", *packages
    end

    def bundle_uefi(firmware_target_dir)
      FileUtils.cp "/usr/share/OVMF/OVMF.fd", File.join(firmware_target_dir, "uefi.fd")
    end

    class Qemu
      def build_flags
        %w[--static]
      end

      def ldflags
        ["-s"]
      end
    end

    private_constant :Qemu

    class Libslirp
      def build
        Dir.chdir(temp_dir) do
          fetch
          _build
        end
      end

      def ldflags
        [File.join(target_path, "build", "libslirp.a")]
      end

      def cleanup
        FileUtils.remove_entry(temp_dir)
      end

      private

      def temp_dir
        @temp_dir ||= Dir.mktmpdir
      end

      def target_path
        @target_path ||= File.join(temp_dir, "libslirp-master")
      end

      def fetch
        download_file("https://gitlab.com/qemu-project/libslirp/-/archive/master/libslirp-master.tar", "libslirp.tar")
        execute "tar", "-xf", "libslirp.tar"
      end

      def _build
        Dir.chdir(target_path) do
          execute "meson", "setup", "-Ddefault_library=static", "build"
          execute "ninja", "-C", "build", "install"
        end
      end
    end

    private_constant :Libslirp

    class Drawterm
      def make_variables
        [
          "CONF=fbdev",
          "AUDIO=none",
          "LDADD=-lm",
          "LDFLAGS=-pthread -static -s"
        ]
      end
    end

    private_constant :Drawterm
  end

  private

  def bundle_resources
    FileUtils.mkdir_p "work"
    FileUtils.cp ["qemu/build/qemu-img", drawterm.binary], "work"
    execute "tar", "-C", "work", "-c", "-f", "resources-#{host.name}.tar", ".", env: { COPYFILE_DISABLE: 1 }
    FileUtils.rm_r "work"
  end
end

def execute(*args, env: {})
  env = env.map { |k, v| [k.to_s, v.to_s] }.to_h
  Kernel.system env, *args, exception: true
end

HTML_CONTENT_TYPES = %w[text/html application/xhtml+xml].freeze

HTML_SIGNATURE = /\A\s*<(?:!doctype\s+html|html[\s>])/i

# Downloads a file, refusing to write anything but the requested payload. A
# retired host that redirects to a landing page answers with a successful
# status and an HTML body, which would otherwise silently be bundled as if it
# were the expected file.
def download_file(url, destination)
  URI.open(url) do |io|
    content = io.read
    validate_download(url, io, content)
    File.binwrite(destination, content)
  end
end

def validate_download(url, io, content)
  raise "Failed to download #{url}: HTTP #{Array(io.status).join(' ')}" unless successful_response?(io)
  raise "Failed to download #{url}: expected a file, got an HTML document" if html?(io, content)
end

def successful_response?(io) = Array(io.status).first.to_s.start_with?("2")

def html?(io, content)
  HTML_CONTENT_TYPES.include?(io.content_type) ||
    HTML_SIGNATURE.match?(content.byteslice(0, 1024).b)
end

def unpack_bzip2(archive)
  execute "bzip2", "-d", archive
end

CIRunner.new.run

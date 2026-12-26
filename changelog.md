# Resources Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

* Bundle `drawterm` in the `resources` tarball, next to `qemu-img`, to run
  commands and transfer files in 9front guests, which have no SSH server. The
  Linux binary is statically linked and built without X11, it's meant to be run
  headless (`drawterm -G`)

### Changed

* Build the macOS bundles for ARM64. ARM64 guests can now use hardware
  acceleration (HVF) on Apple Silicon, where the previous x86-64 bundles ran
  under Rosetta and could only emulate. The file names are unchanged
* Build QEMU without ParavirtualizedGraphics support on macOS. It only served
  macOS guests and doesn't build with the macOS 27 SDK

### Removed

* Drop support for Intel Macs. The last release with macOS bundles that run on
  them is 2.1.0

## [2.1.0] - 2026-11-01

### Added

* Bundle `qemu-system-sparc64`, with OpenBIOS and the VGA option ROM, to
  support NetBSD SPARC64

### Changed

* Bump QEMU to 11.1.3
* Bundle U-Boot for RISC-V 64 from Ubuntu's `2025.10-0ubuntu0.24.04.4`
  package. The previously pinned `2025.10-0ubuntu0.24.04.2` package has been
  removed from the Ubuntu archive, which broke the build

### Fixed

* Fix lost interrupts on QEMU's `sun4u` machine. Under concurrent disk and
  network I/O a NetBSD/sparc64 guest stopped receiving device interrupts for
  good (`cmdide0:0:0: lost interrupt`, `hme0: device timeout`). The bundled
  QEMU now carries a patch to the Sabre PCI host bridge, taken from
  [anyvm-org/netbsd-builder](https://github.com/anyvm-org/netbsd-builder/blob/HEAD/files/qemu-sabre-irq-clobber.patch)

## [2.0.0] - 2026-08-13

### Added

* Bundle `qboot.rom` in the `qemu-system-x86_64` tarball. qboot is the firmware
  for QEMU's `microvm` machine type, and the only one that can boot a PVH kernel
  there, which is how a guest skips the boot loader, the PCI bus and ACPI
  entirely
  ([cross-platform-actions/action#151](https://github.com/cross-platform-actions/action/issues/151))

### Removed

* Stop bundling the Linaro UEFI firmware for ARM64. `linaro_uefi.fd` is no
  longer part of the `qemu-system-aarch64` tarball. Its only consumer, OpenBSD
  ARM64, now boots on the shared edk2 `uefi.fd` with ACPI disabled
  ([cross-platform-actions/action#160](https://github.com/cross-platform-actions/action/pull/160)).
  The Linaro release server it was downloaded from has been retired and
  redirects to a landing page, so 1.1.0 shipped an HTML page in its place

### Fixed

* Fail the build when a download returns an unsuccessful HTTP status or an HTML
  document instead of the requested file
* Verify the contents of the bundled firmware files, not only their presence

## [1.1.0] - 2026-07-26

### Added

* Bundle `qemu-system-riscv64` and U-Boot firmware to support FreeBSD RISC-V 64

## [1.0.0] - 2026-05-29

### Changed

* Bump QEMU to 10.2.3

### Removed

* Remove support for xhyve

## [0.12.0] - 2025-11-22

### Changed

* Bump QEMU to 10.1.2

## [0.11.0] - 2024-02-17

### Changed

* Enable hardware acceleration (KVM) on Linux

## [0.10.0] - 2024-01-05

### Added

* Bundle QEMU UEFI for x86-64

### Changed

* Bump QEMU to 8.2.0

## [0.9.1] - 2023-10-07

### Fixed

* Disable `capstone`

## [0.9.0] - 2023-07-25

### Changed

* Bump QEMU to 8.0.3

## [0.8.0] - 2023-06-11

### Changed

* Bump QEMU to 8.0.2

## [0.7.0] - 2023-01-13

### Added

* Bundle Linaro UEFI for ARM64

### Changed

* Bump QEMU to 7.2.0

## [0.6.0] - 2022-08-27

### Added

* Add support for ARM64 as a target architecture

### Changed

* Strip binaries to save space

## [0.5.1] - 2022-07-14

### Fixed

* Bundling of Bhyve UEFI firmware

## [0.5.0] - 2022-05-27

### Added

* Bundle QEMU EFI firmware

## [0.4.0] - 2022-03-18

### Changed

* Bump QEMU to 6.2.0
* The CI script can now be used on Apple Silicon

## [0.3.1] - 2021-12-06

### Changed

* Statically link all non-system provided libraries on macOS

### Fixed

* Missing QEMU dependency glib ([cross-platform-actions/action#5](https://github.com/cross-platform-actions/action/issues/5))

## [0.3.0] - 2021-10-25

### Added

* Bundle missing firmware

### Removed

* Removed all unused architectures. The only remaining one is x86_64

## [0.2.0] - 2021-09-20

### Added

* Add support for the QEMU hypervisor
* Add support for Linux as the host
* Add support for the following target architectures:
    * aarch64
    * alpha
    * arm
    * hppa
    * i386
    * m68k
    * mips
    * mips64
    * mips64el
    * mipsel
    * ppc
    * ppc64
    * riscv32
    * riscv64
    * s390x
    * sparc
    * sparc64
    * x86_64

## [0.0.1] - 2021-05-05

Initial release.

[Unreleased]: https://github.com/cross-platform-actions/resources/compare/v2.1.0...HEAD

[2.1.0]: https://github.com/cross-platform-actions/resources/compare/v2.0.0...v2.1.0

[2.0.0]: https://github.com/cross-platform-actions/resources/compare/v1.1.0...v2.0.0

[1.1.0]: https://github.com/cross-platform-actions/resources/compare/v1.0.0...v1.1.0

[1.0.0]: https://github.com/cross-platform-actions/resources/compare/v0.12.0...v1.0.0
[0.12.0]: https://github.com/cross-platform-actions/resources/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/cross-platform-actions/resources/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/cross-platform-actions/resources/compare/v0.9.1...v0.10.0
[0.9.1]: https://github.com/cross-platform-actions/resources/compare/v0.9.0...v0.9.1
[0.9.0]: https://github.com/cross-platform-actions/resources/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/cross-platform-actions/resources/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/cross-platform-actions/resources/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/cross-platform-actions/resources/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/cross-platform-actions/resources/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/cross-platform-actions/resources/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/cross-platform-actions/resources/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/cross-platform-actions/resources/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/cross-platform-actions/resources/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/cross-platform-actions/resources/compare/v0.0.1...v0.2.0
[0.0.1]: https://github.com/cross-platform-actions/resources/releases/tag/v0.0.1

<!-- markdownlint-disable MD024 -->
# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.0.0/) and this project adheres to [Semantic Versioning](http://semver.org).

## [v0.14.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.14.0) - 2026-12-14

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.13.0...v0.14.0)

### Added

- Add Ubuntu 26.04 [#128](https://github.com/CrowdStrike/puppet-falcon/pull/128) ([bwitt](https://github.com/bwitt))
- Add maintenance_token support for uninstall-protected sensors [#126](https://github.com/CrowdStrike/puppet-falcon/pull/126) ([ffalor](https://github.com/ffalor))

### Fixed

- Fix proxy settings example rendering in README [#129](https://github.com/CrowdStrike/puppet-falcon/pull/129) ([ffalor](https://github.com/ffalor))
- falconctl: return plain Strings from property getters [#127](https://github.com/CrowdStrike/puppet-falcon/pull/127) ([trident523](https://github.com/trident523))

### Other

- Update CI to Ruby 3.3 and pin actions to commit SHAs [#125](https://github.com/CrowdStrike/puppet-falcon/pull/125) ([ffalor](https://github.com/ffalor))
- Update acceptance-tests.yml [#118](https://github.com/CrowdStrike/puppet-falcon/pull/118) ([ffalor](https://github.com/ffalor))
- Fix devcontainer [#115](https://github.com/CrowdStrike/puppet-falcon/pull/115) ([bwitt](https://github.com/bwitt))
- Remove deprecated `set-output` [#111](https://github.com/CrowdStrike/puppet-falcon/pull/111) ([bwitt](https://github.com/bwitt))
- Add tests for `sensor_download` [#110](https://github.com/CrowdStrike/puppet-falcon/pull/110) ([bwitt](https://github.com/bwitt))

## [v0.13.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.13.0) - 2025-09-01

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.12.0...v0.13.0)

### Other

- Add new OS releases to metadata.json [#108](https://github.com/CrowdStrike/puppet-falcon/pull/108) ([ffalor](https://github.com/ffalor))
- Add Ubuntu 22.04 to metadata [#107](https://github.com/CrowdStrike/puppet-falcon/pull/107) ([bwitt](https://github.com/bwitt))
- Update labeler conffile [#106](https://github.com/CrowdStrike/puppet-falcon/pull/106) ([bwitt](https://github.com/bwitt))
- Update pipeline [#100](https://github.com/CrowdStrike/puppet-falcon/pull/100) ([ffalor](https://github.com/ffalor))

## [v0.12.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.12.0) - 2025-03-27

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.11.0...v0.12.0)

### Other

- Update metadata.json [#98](https://github.com/CrowdStrike/puppet-falcon/pull/98) ([ffalor](https://github.com/ffalor))

## [v0.11.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.11.0) - 2024-08-15

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.10.0...v0.11.0)

### Other

- change symbol to string [#96](https://github.com/CrowdStrike/puppet-falcon/pull/96) ([ffalor](https://github.com/ffalor))
- add version manage accept test [#95](https://github.com/CrowdStrike/puppet-falcon/pull/95) ([ffalor](https://github.com/ffalor))

## [v0.10.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.10.0) - 2024-04-16

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.9.0...v0.10.0)

### Added

- allow proxy settings to be set for sensor download [#89](https://github.com/CrowdStrike/puppet-falcon/pull/89) ([ffalor](https://github.com/ffalor))

## [v0.9.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.9.0) - 2023-11-02

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.8.0...v0.9.0)

### Added

- puppet8 support [#84](https://github.com/CrowdStrike/puppet-falcon/pull/84) ([ffalor](https://github.com/ffalor))

## [v0.8.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.8.0) - 2023-08-30

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.7.1...v0.8.0)

### Added

- Accept Sensitive for CID [#79](https://github.com/CrowdStrike/puppet-falcon/pull/79) ([cocker-cc](https://github.com/cocker-cc))

## [v0.7.1](https://github.com/CrowdStrike/puppet-falcon/tree/v0.7.1) - 2023-05-15

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.7.0...v0.7.1)

### Fixed

- fix: user-agent version logic [#75](https://github.com/CrowdStrike/puppet-falcon/pull/75) ([ffalor](https://github.com/ffalor))

## [v0.7.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.7.0) - 2023-03-30

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.6.1...v0.7.0)

### Added

- Add facts [#62](https://github.com/CrowdStrike/puppet-falcon/pull/62) ([ffalor](https://github.com/ffalor))

### Fixed

- Fix issue with s390x support on sensor API [#66](https://github.com/CrowdStrike/puppet-falcon/pull/66) ([carlosmmatos](https://github.com/carlosmmatos))

## [v0.6.1](https://github.com/CrowdStrike/puppet-falcon/tree/v0.6.1) - 2022-10-31

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.6.0...v0.6.1)

### Fixed

- fix `version` api install method [#56](https://github.com/CrowdStrike/puppet-falcon/pull/56) ([ffalor](https://github.com/ffalor))

## [v0.6.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.6.0) - 2022-10-24

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.5.1...v0.6.0)

### Added

- Add `tags` support for linux [#54](https://github.com/CrowdStrike/puppet-falcon/pull/54) ([ffalor](https://github.com/ffalor))

## [v0.5.1](https://github.com/CrowdStrike/puppet-falcon/tree/v0.5.1) - 2022-10-12

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.5.0...v0.5.1)

### Fixed

- fix version lookup issue [#48](https://github.com/CrowdStrike/puppet-falcon/pull/48) ([ffalor](https://github.com/ffalor))

## [v0.5.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.5.0) - 2022-10-07

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.4.0...v0.5.0)

### Added

- add `aid` to fact `falcon` [#45](https://github.com/CrowdStrike/puppet-falcon/pull/45) ([ffalor](https://github.com/ffalor))

## [v0.4.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.4.0) - 2022-09-22

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.3.1...v0.4.0)

### Added

- add proxy support [#41](https://github.com/CrowdStrike/puppet-falcon/pull/41) ([ffalor](https://github.com/ffalor))

## [v0.3.1](https://github.com/CrowdStrike/puppet-falcon/tree/v0.3.1) - 2022-09-01

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.3.0...v0.3.1)

### Fixed

- Version tracking issues [#38](https://github.com/CrowdStrike/puppet-falcon/pull/38) ([mtkraai](https://github.com/mtkraai))

## [v0.3.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.3.0) - 2022-08-23

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.2.1...v0.3.0)

### Added

- Add mac install support [#35](https://github.com/CrowdStrike/puppet-falcon/pull/35) ([ffalor](https://github.com/ffalor))
- add arm64 support [#33](https://github.com/CrowdStrike/puppet-falcon/pull/33) ([ffalor](https://github.com/ffalor))

### Fixed

- Fix incorrect arm64 assumptions [#36](https://github.com/CrowdStrike/puppet-falcon/pull/36) ([ffalor](https://github.com/ffalor))

## [v0.2.1](https://github.com/CrowdStrike/puppet-falcon/tree/v0.2.1) - 2022-07-09

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.2.0...v0.2.1)

### Fixed

- fix package `os_version` query [#30](https://github.com/CrowdStrike/puppet-falcon/pull/30) ([ffalor](https://github.com/ffalor))

## [v0.2.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.2.0) - 2022-07-07

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/v0.1.0...v0.2.0)

### Added

- Add windows support for falcon [#27](https://github.com/CrowdStrike/puppet-falcon/pull/27) ([ffalor](https://github.com/ffalor))

## [v0.1.0](https://github.com/CrowdStrike/puppet-falcon/tree/v0.1.0) - 2022-04-19

[Full Changelog](https://github.com/CrowdStrike/puppet-falcon/compare/de2b319e3814b7090dc645138151eb842920e153...v0.1.0)

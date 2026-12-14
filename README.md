# falcon

## Table of Contents

1. [Description](#description)
1. [Usage - Configuration options and additional functionality](#usage)
1. [Limitations - OS compatibility, etc.](#limitations)
1. [`api` vs `local` install methods](#api-vs-local-install-methods)
1. [Development - Guide for contributing to the module](#development)
1. [License](#license)

## Description

The `falcon` module installs, configures, and manages the `falcon` service across multiple operating systems and distributions.

> **Note**: `puppet-falcon` is an open source project, not a CrowdStrike product. As such, it carries no formal support, expressed or implied.

## Usage

All parameters for the falcon module are contained within the main `falcon` class. There are many options that will modify what the module does. Refer to [REFERENCE.md](./REFERENCE.md) for more details.

Below are some of the common use cases.

> **Note**: `falcon` packages are not public so this module has two options for installing the falcon sensor. Using the `install_method` parameter you can choose `api` or `local`. `api` is the default. More information is outlined in [API vs Local install methods](#api-vs-local-install-methods).

### Basic Install, Configure, and Manage the service

```puppet
# using the `api` method

class {'falcon':

  client_id     => Sensitive('12346'),
  client_secret => Sensitive('12345'),
  cid           => 'AJKQUI123JFKSDFJK`
}
```

```puppet
# using the `local` method

$package_options = {
  'ensure' => 'present',
  'source' => '/tmp/sensor.rpm'
  # any other attributes that are valid for the package resource
}

class {'falcon':
  install_method  => 'local',
  package_options => $package_options,
  cid             => 'AJKQUI123JFKSDFJK`
}
```

---

### Using the `api` install method

The `api` install methods uses the API to download the sensor package. The version of the package that is downloaded are determined by the parameters passed to the module.

There are three parameters that alter the behavior of the `api` install method. Only one of these parameters can be used at a time, and they are evaluated in the order they are listed below.

- `version` - Will download the sensor package matching the version you specify.
- `update_policy` - Will download the version specified by the update policy.
- `version_decrement` - Will download the `n`th version before the current version.

The drawbacks to using the `api` install method are outlined in [API vs Local install methods](#api-vs-local-install-methods).

Examples for each are below.
**Using the `version` parameter**

This takes precedence over `update_policy` and `version_decrement`.

```puppet
class { 'falcon':
  client_id     => Sensitive('12346'),
  client_secret => Sensitive('12345'),
  version       => '1.0.0',
  cid           => 'AJKQUI123JFKSDFJK`
}
```

**Using the `update_policy` parameter**

This takes precedence over the `version_decrement` parameter.

```puppet
class { 'falcon':
  client_id     => Sensitive('12346'),
  client_secret => Sensitive('12345'),
  update_policy => 'platform_default',
  cid           => 'AJKQUI123JFKSDFJK`
}
```

**Using the `version_decrement` parameter**

Use `version_decrement` to download the `n-x` version.

A value of `0` will download the latest version, and a value of `2` will download the `n-2` version (`2` releases behind latest).

```puppet
class { 'falcon':
  client_id         => Sensitive('12346'),
  client_secret     => Sensitive('12345'),
  version_decrement => 2,
  cid               => 'AJKQUI123JFKSDFJK`
}
```

---

### Using the `local` install method

The `local` install method gives you full control on how the sensor is installed.

Some reasons you may use this method are:

- You want to install the sensor from a local file
- You have your own package management system

You can learn more about the `local` install method in [API vs Local install methods](#api-vs-local-install-methods).

When you use the `local` install method, `package_options` is required. Parameters in `package_options` are passed to the the `package` resource. You must provide any required parameters for the `package` resource except the `name` parameter. The module will pick the appropriate name based on the operating system. You can still override the name by specifying the `name` property in the `package_options` hash.

```puppet
# Using a local file

file {'/tmp/sensor.rpm':
  ensure => 'present',
  source => 'https://company-filer-server.com/sensor.rpm'
}

class {'falcon':
  install_method => 'local',
  package_options => {
    'ensure' => 'present',
    'source' => '/tmp/sensor.rpm'
  },
  require => File['/tmp/sensor.rpm']
}
```

```puppet
# Using a http source

class {'falcon':
  install_method => 'local',
  package_options => {
    'ensure' => 'present',
    'source' => 'http://example.com/sensor.rpm'
  }
}
```

```puppet
# Overriding the name parameter

class {'falcon':
  install_method => 'local',
  package_options => {
    'ensure' => 'present',
    'source' => '/tmp/sensor.rpm',
    'name'   => 'falcon-sensor'
  }
}
```

---

### Removing the Installer file

When `install_method` is `api` you can use the `cleanup_installer` parameter to remove the installer file after installation.

```puppet
class { 'falcon':
  client_id         => Sensitive('12346'),
  client_secret     => Sensitive('12345'),
  cleanup_installer => true,
  cid               => 'AJKQUI123JFKSDFJK`
}
```

---

### Overriding the default Package parameters

You can override any parameter that is passed to the `package` resource using the `package_options` parameter. [Valid Package Parameters](https://puppet.com/docs/puppet/7/types/package.html)

This works the same in both `api` and `local` install methods.

On Windows the module sets `install_options` (`/install /quiet /norestart` plus the registration arguments) and `uninstall_options` (`/quiet /norestart`) by default. Both can be overridden in `package_options`.

On Windows the module installs the sensor with its own `falcon_windows` package provider, which extends the built-in `windows` provider with support for downgrades and maintenance tokens. The sensor installer refuses in-place downgrades, so `falcon_windows` uninstalls the sensor and then installs the requested version, and the host gets a new AID. If `package_options` sets `provider` to `windows`, the module uses `falcon_windows` instead. Any other provider is used as given, but it can't be combined with `maintenance_token`.

```puppet
$package_options = {
  'provider' => 'rpm',
  'install_options' => '--force',
}

class { 'falcon':
  package_options => $package_options
}
```

---

### Opt out of the module installing the package

```puppet
class {'falcon':
  package_manage => false
  # ... other required params
}
```

---

### Opt out of the module configuring the agent - _Linux Only_

> **Note** The windows agent can only be configured at install time. The Linux agent ships with `falconctl` that allows puppet to configure the agent after install. For example: updating the `cid` property in your resource will update the `cid` on the linux agent on the next run, but not the windows.

```puppet
class {'falcon':
  config_manage => false
  # ... other required params
}
```

---

### Opt out of the module controlling the service

```puppet
class {'falcon':
  service_manage => false
  # ... other required params
}
```

---

### Maintenance tokens (uninstall protection)

Sensors in a policy with uninstall and maintenance protection reject package and configuration changes unless a maintenance token is supplied. Set `maintenance_token` so puppet can still upgrade, downgrade, remove and reconfigure the sensor.

`maintenance_token` accepts three forms:

- `host`: reveals this host's own token from the Falcon API, looked up by the sensor's AID.
- `bulk`: reveals the bulk maintenance token. Required when the sensor is in bulk maintenance mode, where only the bulk token is accepted.
- Any other string: used as the literal token.

```puppet
class {'falcon':
  maintenance_token => 'host',
  # ... other required params
}
```

```yaml
# Hiera
falcon::maintenance_token: host
```

Store a literal token encrypted, for example with Hiera eyaml, and convert it to `Sensitive` so it is redacted from logs and reports:

```yaml
lookup_options:
  falcon::maintenance_token:
    convert_to: Sensitive

falcon::maintenance_token: ENC[PKCS7,...]
```

`host` and `bulk` require `client_id` and `client_secret` with the `Sensor update policies: Write` scope, even when `install_method` is `local`. Every reveal is audit-logged in Falcon.

On Linux the token is applied with `falconctl` only when the package or `falconctl` settings are about to change and protection is armed (or its status can't be read for 60 seconds). A run with nothing to change applies no token and reveals nothing; a resource with `noop` set counts as unchanged. On Windows the `falcon_windows` package provider passes the token to the installer as `MAINTENANCE_TOKEN` on every upgrade, downgrade and uninstall, except that `host` passes none when the sensor has no AID (it never registered, so no policy protects it); another package provider in `package_options` fails the run.

With `install_method => local`, or with `package_manage => false` and `config_manage` on Linux, `host` and `bulk` make one extra OAuth call per compile to get a bearer token. With `api` and `package_manage` enabled, the download's bearer token is reused.

On Linux, if the package or `falconctl` change fails after the token was applied, the sensor stays unarmed until its next restart. The run warns when a token was applied and the sensor is still unarmed 60 seconds after the last change, for example with `service_manage => false`.

To remove a protected sensor, stop managing its configuration and service as well:

```puppet
class { 'falcon':
  maintenance_token => 'host',
  config_manage     => false,
  service_manage    => false,
  package_options   => { 'ensure' => 'absent' },
  # ... other required params
}
```

A literal token is stored in plain text in the compiled catalog and in the agent's cached catalog; `Sensitive` only redacts logs and reports. Compiling with `--debug` also logs Hiera lookup values, including a literal token, because Puppet's lookup debugging prints each value it finds. `host` and `bulk` keep the token out of the catalog: it is revealed on the agent, only when a change needs it. The catalog does hold a short-lived (30 minute) API bearer token, as it already does for the `api` install method.

To guard your own resources, declare `falcon_maintenance_token` directly. It applies the token before any resource in `prior_to` changes. On Linux it works with any package provider; on Windows set `provider => 'falcon_windows'` on the sensor's package.

```puppet
falcon_maintenance_token { 'falcon tags':
  token        => 'host',
  prior_to     => [Falconctl['falcon']],
  bearer_token => falcon::api_bearer_token($client_id, $client_secret, 'api.crowdstrike.com'),
  falcon_cloud => 'api.crowdstrike.com',
}
```

`falconctl` accepts the token only on its command line. On Linux the token is visible in the process list (`/proc/<pid>/cmdline`) for the second or so `falconctl` runs, and for up to 60 seconds of retries right after a sensor upgrade. Any local user can read it unless `/proc` is mounted with `hidepid=1` or `hidepid=2`. On Windows the installer's command line is visible to administrators only; Puppet's `--debug` output shows it as `[redacted]`. Process auditing that records command lines (auditd `execve` rules, Windows event 4688 with command-line logging, Sysmon, EDR telemetry) keeps a copy of the token wherever those logs go. Prefer `host` over `bulk` or a literal bulk token: a host token only unlocks that one host, while the bulk token works on every host in bulk maintenance mode.

Policy changes, such as enabling bulk maintenance mode, can take 30 minutes or more to reach the sensor. A token rejected by the sensor fails the run until the policy and token agree.

macOS is not supported.

---

### Registering a `cid`

```puppet
class {'falcon':
  cid => 'AJKQUI123JFKSDFJK`
  # ... other required params
}
```

---

### Registering a `cid` with a provisioning token

If your company requires a provisioning token to register a agent, you can use the `provisioning_token` parameter.

```puppet
class {'falcon':
  cid                => 'AJKQUI123JFKSDFJK`,
  provisioning_token => '1234567890'
  # ... other required params
}
```

### Setting proxy settings

You can use the `proxy_host`, `proxy_port`, and `proxy_enabled` parameters to configure proxy settings for your agent.

> **Note** Mac installs have no proxy settings specific to the agent. Instead it uses the OS's proxy settings. Passing values to these parameters won't configure any proxy settings for Mac.

```puppet
class {'falcon':
  cid                => 'AJKQUI123JFKSDFJK',
  provisioning_token => '1234567890',
  proxy_host         => 'neptune.example.com',
  proxy_port         => '8080',
  proxy_enabled      => true,
  # ... other required params
}
```

---

### Pinning the agent version

If you want to pin the agent version to a specific version using the `api` install method then you can set `version_manage` to true.

In our example below we use `version_decrement`, but it works the same for all. Puppet will consult the API to determine what version `version_decrement => 2` resolves to. It then will download that version and ensure it is installed.

Each subsequent run it will check the api to see if the version returned is the one installed. If for example, a new version is released it would cause the version returned from the check to change causing the agent to be upgraded to the new `n-2` version.

> **warning**: This causes the module to consult the API every run to ensure the version the API returns is the version that is installed. This could cause rate limit issues for large deployments. If you want to have automated upgrades/downgrades and use the `api` install method it is generally suggested to set `version_manage` to `false` and allow the CrowdStrike Update Policy to do the upgrades/downgrades instead of Puppet.

```puppet
class {'falcon':
  version_manage => true
  client_id      => Sensitive('12346'),
  client_secret  => Sensitive('12345'),
  update_policy  => 'platform_default'
  cid            => 'AJKQUI123JFKSDFJK`
  # ... other required params
}
```

Using the `install_method` of `local`

```puppet
class {'falcon':
  install_method => 'local',
  package_options => {
    'ensure' => '32.4.3',
    'source' => '/tmp/sensor-32.4.3.rpm'
  }
}
```

---

## `api` vs `local` install methods

Generally the `api` method will be fine for most use cases if `version_manage` is set to `false`. If `version_manage` is set to `true` you may run into api rate limits.

You can use `local` install method if you want full control and don't want to leverage the API.

---

### Why are there two install methods?

Generally Puppet modules that manage a package control the full lifecycle of that package from installation to removal. The fact CrowdStrike agent packages are not public makes this hard.

We still wanted to give a hands off way of quickly getting a package installed so we created the `api` install method. This method will require you to provide api credentials, and then we will download the correct package version from the CrowdStrike API. There are parameters that let you control the behavior like setting `update_policy`. This will cause the module to download the correct version based on what the update policy suggests. [Examples of each here](#using-the-api-install-method).

However, this method might not be suitable for everyone so the `local` install method was created that gives you full control on how the sensor is installed.

---

### How the `api` install method works

The api install method will use the falcon api to download the correct package version. The correct package version depends on what parameters you provide. You can see [Examples of each here](#using-the-api-install-method).

The first run will cause Puppet to call the appropriate CrowdStrike apis to get the information needed to download the sensor package. It will then download the sensor package. After that, normal puppet resources take over.

If you set `version_manage` to `true` every run will cause the module to consult the CrowdStrike API to get the appropriate package version. Then it will determine if the installed version is the same as the returned version. If they are not the same, then it will download the correct package version and do the appropriate install/update/downgrade actions.

If you set `version_manage` to `false` then api calls will only happen when the CrowdStrike sensor is not installed.

---

### API rate limits

The main limitation of the `api` install method is api rate limits. We haven't hit them ourselves, but it may be possible for large installations to hit a rate limit when using the `api` install method with `version_manage` set to `true`.

Each time Puppet compiles a catalog for a node it uses the API to determine what version of the agent should be installed. If the agent is already on the correct version then no further apis calls are made.

Setting `version_manage` to `false` will prevent any api calls unless the agent is not installed.

---

### Reducing API calls

The best way to reduce API calls is to set `version_manage` to `false`. This will ensure the only time the API is called is when the agent is not installed. This should prevent API rate limit issues.

---

## Installing on MacOS

Apple platforms require a Mobile Device Management (MDM) profile to install kernel extensions without user prompting. Because of this limitation, this module will only download and install the Falcon Sensor. The Mac deployment guide in the CrowdStrike documentation outlines the steps required to configure the Mac sensor to start reporting to a `CID`.

## Development

If you want to develop new content or improve on this collection, please open an issue or create a pull request. All contributions are welcome!

## License

See the [LICENSE](LICENSE) for more information.

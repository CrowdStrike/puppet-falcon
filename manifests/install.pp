# @summary
#   This class handles falcon sensor package.
#
# @api private
#
class falcon::install {
  if $falcon::package_manage {
    if $falcon::install_method == 'api' {
      if !($falcon::client_id and $falcon::client_secret) {
        fail("client_id and client_secret are required when install_method is 'api'")
      }

      $config = {
        'version' => $falcon::version,
        'falcon_cloud' => $falcon::falcon_cloud,
        'update_policy' => $falcon::update_policy,
        'sensor_tmp_dir' => $falcon::sensor_tmp_dir,
        'version_decrement' => $falcon::version_decrement,
      }
      $info = falcon::sensor_download_info($falcon::client_id, $falcon::client_secret, $config, $falcon::sensor_dl_proxy_host, $falcon::sensor_dl_proxy_port) # lint:ignore:140chars

      if $falcon::version_manage or ($facts['falcon'].dig('version') in ['absent', undef]) {
        sensor_download { 'Download Sensor Package':
          ensure         => 'present',
          version_manage => $falcon::version_manage,
          version        => $info['version'],
          file_path      => $info['file_path'],
          sha256         => $info['sha256'],
          bearer_token   => $info['bearer_token'],
          falcon_cloud   => $falcon::falcon_cloud,
          proxy_host     => $falcon::sensor_dl_proxy_host,
          proxy_port     => $falcon::sensor_dl_proxy_port,
          before         => Package['falcon'],
        }

        if $falcon::maintenance_token_value {
          Sensor_download['Download Sensor Package'] -> Falcon_maintenance_token['falcon package']
        }
      }

      if $falcon::version_manage {
        $ensure = $info['version']
      } else {
        $ensure = 'present'
      }

      if $falcon::cleanup_installer {
        file { 'Ensure Package is Removed':
          ensure  => 'absent',
          path    => $info['file_path'],
          require => Package['falcon'],
        }
      }

      $package_options = {
        'ensure' => $ensure,
        'name'   => $falcon::package_name,
        'source' => $info['file_path'],
      } + $falcon::package_options
    }

    if $falcon::install_method == 'local' {
      $package_options = { 'name' => $falcon::package_name } + $falcon::package_options
    }

    if $facts['kernel'] == 'windows' {
      # falcon_windows extends the windows provider with downgrade and maintenance token support.
      $requested_provider = $falcon::package_options['provider']
      if !$requested_provider or $requested_provider in ['windows', 'falcon_windows'] {
        $windows_provider = { 'provider' => 'falcon_windows' }
      } elsif $falcon::maintenance_token_value {
        fail('maintenance_token on Windows requires the windows package provider')
      } else {
        $windows_provider = {}
      }

      unless $falcon::cid {
        fail('CID is required to install the Falcon Sensor on Windows')
      }

      $install_args = {
        'CID' => $falcon::cid.unwrap,
        'ProvToken' => $falcon::provisioning_token,
        'APP_PROXYNAME' => $falcon::proxy_host,
        'APP_PROXYPORT' => $falcon::proxy_port,
        'PROXYDISABLE' => $falcon::proxy_enabled,
      } + $falcon::install_args

      $_package_options = {
        'install_options' => ['/install', '/quiet', '/norestart'] + falcon::win_install_options($install_args),
        'uninstall_options' => ['/quiet', '/norestart'],
      } + $package_options + $windows_provider
    } else {
      $_package_options = $package_options
    }

    package { 'falcon':
      * => $_package_options,
    }
  }
  $maintenance_keyword = $falcon::maintenance_token_value =~ Enum['host', 'bulk']
  $maintenance_declared = $falcon::package_manage or ($falcon::config_manage and $facts['kernel'] == 'Linux')

  if $maintenance_keyword and $maintenance_declared {
    if $falcon::package_manage and $falcon::install_method == 'api' {
      $maintenance_bearer_token = $info['bearer_token']
    } else {
      $maintenance_bearer_token = falcon::api_bearer_token($falcon::client_id, $falcon::client_secret, $falcon::falcon_cloud, $falcon::sensor_dl_proxy_host, $falcon::sensor_dl_proxy_port) # lint:ignore:140chars
    }
  } else {
    $maintenance_bearer_token = undef
  }

  if $falcon::maintenance_token_value {
    # Shared by the falcon_maintenance_token resources here and in falcon::config.
    $maintenance_token_params = {
      'token'        => Sensitive($falcon::maintenance_token_value),
      'bearer_token' => $maintenance_bearer_token,
      'falcon_cloud' => $falcon::falcon_cloud,
      'proxy_host'   => $falcon::sensor_dl_proxy_host,
      'proxy_port'   => $falcon::sensor_dl_proxy_port,
    }

    if $falcon::package_manage {
      falcon_maintenance_token { 'falcon package':
        prior_to => [Package['falcon']],
        *        => $maintenance_token_params,
      }
    }
  }
}

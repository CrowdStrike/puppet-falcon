# @summary
#   This class handles the configuration of the falcon server.
#
# @api private
#
class falcon::config {
  if $falcon::config_manage and $facts['kernel'] == 'Linux' {
    falconctl { 'falcon':
      cid                => $falcon::cid.unwrap,
      provisioning_token => $falcon::provisioning_token,
      proxy_host         => $falcon::proxy_host,
      proxy_port         => $falcon::proxy_port,
      proxy_enabled      => $falcon::proxy_enabled,
      tags               => $falcon::tags,
      tag_membership     => $falcon::tag_membership,
    }

    if $falcon::maintenance_token_value {
      falcon_maintenance_token { 'falcon config':
        token        => Sensitive($falcon::maintenance_token_value),
        prior_to     => [Falconctl['falcon']],
        bearer_token => $falcon::install::maintenance_bearer_token,
        falcon_cloud => $falcon::falcon_cloud,
        proxy_host   => $falcon::sensor_dl_proxy_host,
        proxy_port   => $falcon::sensor_dl_proxy_port,
      }
    }
  }
}

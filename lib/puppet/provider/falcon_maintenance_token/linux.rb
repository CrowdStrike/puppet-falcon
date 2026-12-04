require_relative '../../puppet_x/maintenance_token'

Puppet::Type.type(:falcon_maintenance_token).provide(:linux) do
  desc 'Applies the maintenance token with falconctl when a prior_to resource has a pending change and the sensor is armed.'

  confine kernel: :Linux
  defaultfor kernel: :Linux

  class << self
    # True once this run has applied a maintenance token.
    attr_accessor :token_applied
  end

  # Warns at the end of the run if a token was applied and the sensor is still unarmed.
  # A sensor restarted during the run reads unarmed until it is back up, so wait for it to re-arm before warning.
  def self.post_resource_eval(interval: 5, timeout: 60)
    applied = token_applied
    self.token_applied = false
    return unless applied
    # The run removed the sensor.
    return unless FalconMaintenanceToken.sensor_installed?

    status = FalconMaintenanceToken.protection_status
    return unless unarmed?(status)

    Puppet.debug("Falcon sensor is unarmed after applying the maintenance token; waiting up to #{timeout} seconds for it to re-arm")
    waited = 0
    while waited < timeout
      FalconMaintenanceToken.pause(interval)
      waited += interval
      status = FalconMaintenanceToken.protection_status
      # Armed again, or protection disabled: nothing to warn about.
      return if status && !unarmed?(status)
    end

    Puppet.warning(FalconMaintenanceToken::STILL_UNARMED) if unarmed?(status)
  end

  # True if the status parsed as protection enabled but not armed.
  def self.unarmed?(status)
    !status.nil? && status[:enabled] && !status[:armed]
  end
  private_class_method :unarmed?

  # Returns the plain-String token, revealing it from the Falcon API at most once per resource per run.
  # - context - free text for the audit message.
  def token(context)
    @token ||= FalconMaintenanceToken.resolve(resource[:token], resource.api_opts, context)
  end

  def unlock_needed?
    refs = resource.prior_to_refs.join(', ')

    unless FalconMaintenanceToken.pending_change?(resource[:prior_to])
      Puppet.debug("#{resource}: no pending changes to #{refs}; maintenance token not needed")
      return false
    end

    unless FalconMaintenanceToken.sensor_installed?
      Puppet.debug("#{resource}: #{FalconMaintenanceToken::FALCONCTL} not found; maintenance token not needed")
      return false
    end

    unless FalconMaintenanceToken.aid_set?
      Puppet.debug("#{resource}: sensor has no AID (not registered); no protection policy can be active")
      return false
    end

    status = FalconMaintenanceToken.wait_for_protection_status
    if status.nil?
      Puppet.debug("#{resource}: unable to read the maintenance protection status; applying the maintenance token anyway")
      return true
    end

    unless status[:enabled] && status[:armed]
      Puppet.debug("#{resource}: maintenance protection is not enabled and armed (#{status.inspect}); maintenance token not needed")
      return false
    end

    true
  end

  def unlock
    FalconMaintenanceToken.apply_token(token(resource.prior_to_refs.join(', ')), FalconMaintenanceToken.mode_label(resource[:token]))
    self.class.token_applied = true
  end
end

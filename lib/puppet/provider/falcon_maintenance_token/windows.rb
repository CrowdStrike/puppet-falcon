require_relative '../../puppet_x/maintenance_token'

Puppet::Type.type(:falcon_maintenance_token).provide(:windows) do
  desc 'Supplies the maintenance token to the falcon_windows package provider. The Windows sensor has no unlocked state, so this provider changes nothing itself.'

  confine kernel: :windows
  defaultfor kernel: :windows

  # Returns the plain-String token, revealing it from the Falcon API at most once per resource per run.
  # - context - free text for the audit message.
  def token(context)
    @token ||= FalconMaintenanceToken.resolve(resource[:token], resource.api_opts, context)
  end

  # The installer takes the token on every run, so there is nothing to unlock ahead of time.
  def unlock_needed?
    false
  end

  def unlock; end
end

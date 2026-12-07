require_relative '../../puppet_x/maintenance_token'

Puppet::Type.type(:falcon_maintenance_token).provide(:windows) do
  desc 'Changes nothing: the Windows sensor has no unlocked state, and the falcon_windows package provider passes the token to the installer.'

  confine kernel: :windows
  defaultfor kernel: :windows

  # The installer takes the token on every run, so there is nothing to unlock ahead of time.
  def unlock_needed?
    false
  end

  def unlock; end
end

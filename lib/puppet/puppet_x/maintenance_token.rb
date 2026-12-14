require_relative 'falconapi'

# Helpers shared by the falcon_maintenance_token type, its providers and the
# falcon_windows package provider.
#
# Token values are never logged, raised or interpolated into any message.
module FalconMaintenanceToken
  KEYWORDS  = ['host', 'bulk'].freeze
  FALCONCTL = '/opt/CrowdStrike/falconctl'.freeze

  # How often and for how long the sensor is polled while it starts or re-arms, in seconds.
  POLL_INTERVAL = 5
  POLL_TIMEOUT  = 60

  NOT_RUNNING = "Falcon sensor is not running; cannot apply the maintenance token (waited #{POLL_TIMEOUT} seconds).".freeze
  STILL_UNARMED = 'Falcon sensor is still unarmed after applying the maintenance token; it re-arms when the sensor restarts.'.freeze

  OUTPUT_ACCEPTED    = 'Token validation successful'.freeze
  OUTPUT_REJECTED    = 'Token validation unsuccessful'.freeze
  OUTPUT_DISABLED    = 'Cannot accept input when protection is disabled'.freeze
  OUTPUT_NOT_RUNNING = 'Could not open uninstall token file'.freeze

  WINDOWS_AID_REG_PATHS = [
    'SYSTEM\CrowdStrike\{9b03c1d9-3138-44ed-9fae-d9f4c034b88d}\{16e0423f-7058-48c9-a204-725362b67639}\Default',
    'SYSTEM\CurrentControlSet\Services\CSAgent\Sim',
  ].freeze

  # Human label for the configured value: 'host', 'bulk' or 'literal token'. Never the value itself.
  def self.mode_label(value)
    KEYWORDS.include?(value) ? value : 'literal token'
  end

  # Returns the plain-String token for a configured value:
  #   'host' -> reveal(current_aid), 'bulk' -> reveal('MAINTENANCE'), anything else -> value itself.
  # - api_opts - { bearer_token:, falcon_cloud:, proxy_host:, proxy_port: }
  # - context - free text for the audit message.
  def self.resolve(value, api_opts, context)
    case value
    when 'host'
      reveal(current_aid, api_opts, context)
    when 'bulk'
      reveal('MAINTENANCE', api_opts, context)
    else
      value
    end
  end

  # Audit message recorded by the Falcon API for each reveal.
  def self.audit_message(context)
    "puppet-falcon #{Puppet[:certname]}: #{context}"
  end

  # Returns the sensor AID of this host. Raises Puppet::Error if it can't be determined.
  def self.current_aid
    aid = Puppet::Util::Platform.windows? ? windows_aid : linux_aid
    raise Puppet::Error, 'Unable to determine the Falcon sensor AID; maintenance_token host requires an installed, registered sensor.' if aid.nil? || aid.empty?

    aid
  end

  # True if the sensor reports an AID. Never raises.
  # A sensor without an AID has never registered, so no protection policy can be active on it.
  def self.aid_set?
    aid = Puppet::Util::Platform.windows? ? windows_aid : linux_aid
    !(aid.nil? || aid.empty?)
  rescue Puppet::ExecutionFailure, SystemCallError => e
    Puppet.debug("Unable to read the Falcon sensor AID: #{e}")
    false
  end

  # Linux only: true if falconctl exists.
  def self.sensor_installed?
    File.exist?(FALCONCTL)
  end

  # Linux only: returns { enabled: true/false, armed: true/false } or nil if the output is unparseable.
  def self.protection_status
    output = Puppet::Util::Execution.execute([FALCONCTL, '-g', '--protection-status'], failonfail: false, combine: true).to_s
    enabled = output[%r{Enabled=(True|False)}i, 1]
    armed = output[%r{Armed=(True|False)}i, 1]

    if enabled.nil? || armed.nil?
      Puppet.debug("Unable to parse falconctl protection status: #{output.strip}")
      return nil
    end

    { enabled: enabled.casecmp?('true'), armed: armed.casecmp?('true') }
  end

  # Linux only: polls protection_status until it parses or POLL_TIMEOUT passes.
  # Returns the status, or nil if it never parsed.
  def self.wait_for_protection_status
    poll("Unable to read the Falcon sensor protection status; checking again in #{POLL_INTERVAL} seconds") { protection_status }
  end

  # Linux only: applies the maintenance token with falconctl and verifies the sensor is no longer armed.
  # - token - the plain-String token.
  # - label - the mode label used in error messages.
  def self.apply_token(token, label)
    cmd = [FALCONCTL, '-s', '-f', "--maintenance-token=#{token}"]
    output = poll("Falcon sensor is not running yet; retrying the maintenance token in #{POLL_INTERVAL} seconds") do
      result = run_sensitive(cmd)
      result unless result.include?(OUTPUT_NOT_RUNNING)
    end
    raise Puppet::Error, NOT_RUNNING if output.nil?

    status = protection_status
    return if status && status[:armed] == false
    return if status.nil? && output.include?(OUTPUT_ACCEPTED)

    raise Puppet::Error, rejected(label) if output.include?(OUTPUT_REJECTED)
    return if output.include?(OUTPUT_DISABLED)

    raise Puppet::Error, "Failed to apply maintenance token: the sensor is still armed. falconctl said: #{redact(output.strip, token)}"
  end

  # Message for a token the sensor rejected.
  def self.rejected(label)
    "maintenance_token (#{label}) was rejected by the sensor. In bulk maintenance mode only the bulk token is accepted; " \
    'otherwise only the host\'s own token works. A policy change can take 30 minutes or more to reach the sensor.'
  end

  # True if any resource has a property with a should value that is not safe_insync? with its retrieved current value.
  # A resource whose ensure should be :absent and already is counts as no change.
  # A resource without a suitable provider yet (for example Falconctl before the sensor is installed) counts as no change.
  # A resource with noop set counts as no change, unless the whole run is noop.
  # - resources - Array of Puppet::Type catalog resources.
  def self.pending_change?(resources)
    resources.any? do |resource|
      # A noop resource won't change. Under --noop the token resource is noop too, so the run still reports it.
      if resource.noop? && !Puppet[:noop]
        Puppet.debug("#{resource} is noop; treating it as unchanged")
        next false
      end

      # suitable? assigns the default provider once one is available, as the transaction does.
      unless resource.suitable?
        Puppet.debug("#{resource} has no suitable provider yet; treating it as unchanged")
        next false
      end

      current_values = resource.retrieve_resource.to_hash

      # If should be absent and is absent, the other properties don't matter
      # (and may trigger false positives).
      prop_ensure = resource.property(:ensure)
      if prop_ensure && prop_ensure.should == :absent && prop_ensure.safe_insync?(current_values[:ensure])
        next false
      end

      resource.properties.any? do |property|
        property.should && !property.safe_insync?(current_values[property.name])
      end
    end
  end

  # Sleeps for the given number of seconds. Separate so specs can stub it.
  def self.pause(seconds)
    Kernel.sleep(seconds)
  end

  # Calls the block every POLL_INTERVAL seconds, logging retry_message before each retry, until it returns a truthy
  # value or POLL_TIMEOUT passes. Returns the block's last value.
  def self.poll(retry_message)
    waited = 0
    loop do
      result = yield
      return result if result || waited >= POLL_TIMEOUT

      Puppet.debug(retry_message)
      pause(POLL_INTERVAL)
      waited += POLL_INTERVAL
    end
  end

  # Reveals the maintenance token for device_id and returns it as a plain String.
  # - api_opts - keyword arguments for FalconApi.new.
  def self.reveal(device_id, api_opts, context)
    Puppet.debug("Revealing the maintenance token for device_id #{device_id} from the Falcon API (#{context})")
    FalconApi.new(**api_opts).reveal_uninstall_token(device_id, audit_message(context)).unwrap
  end

  # Runs a command that carries a token and returns its combined output as a String.
  def self.run_sensitive(cmd)
    Puppet::Util::Execution.execute(cmd, sensitive: true, failonfail: false, combine: true).to_s
  end

  # Removes the token from text.
  def self.redact(text, token)
    return text if token.nil? || token.empty?

    text.gsub(token, '<REDACTED>')
  end

  def self.linux_aid
    output = Puppet::Util::Execution.execute([FALCONCTL, '-g', '--aid'], failonfail: false, combine: true).to_s
    output[%r{aid="([0-9a-fA-F]+)"}, 1]
  end

  def self.windows_aid
    require 'win32/registry'

    WINDOWS_AID_REG_PATHS.each do |reg_path|
      Win32::Registry::HKEY_LOCAL_MACHINE.open(reg_path) do |reg|
        return reg.read('AG')[-1].unpack1('H*')
      end
    rescue Win32::Registry::Error => e
      Puppet.debug("Registry exception reading #{reg_path}: #{e}")
    end
    nil
  end

  private_class_method :poll, :reveal, :run_sensitive, :redact, :linux_aid, :windows_aid
end

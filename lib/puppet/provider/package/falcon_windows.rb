require_relative '../../puppet_x/maintenance_token'

Puppet::Type.type(:package).provide(:falcon_windows, parent: :windows, source: :windows) do
  desc <<-DESC
    Windows package provider for the CrowdStrike Falcon sensor. It is the `windows` provider with two additions:

    * A downgrade uninstalls the sensor and then installs the requested version, because the sensor installer refuses
      in-place downgrades. The host gets a new AID.
    * When a `falcon_maintenance_token` resource lists this package in its `prior_to`, `MAINTENANCE_TOKEN=<token>` is
      added to the installer's options for every run against an installed sensor (upgrade, downgrade and uninstall). A
      fresh install doesn't need a token, so none is revealed.
  DESC

  # Confines and declared features are not inherited from the parent provider.
  confine 'os.name' => :windows

  has_feature :installable
  has_feature :uninstallable
  has_feature :install_options
  has_feature :uninstall_options
  has_feature :versionable

  # The installer exits with this code when uninstall protection is on and the token is missing or wrong.
  self::ERROR_MAINTENANCE_TOKEN_REJECTED = 106

  def install
    current = properties[:ensure]
    # A fresh install needs no token.
    return super if [nil, :absent, :purged].include?(current)

    desired = resource[:ensure]
    if downgrade?(current, desired)
      check_source
      debug("Downgrading from #{current} to #{desired}: uninstalling the sensor first")
      uninstall('downgrade')
      return super
    end

    with_maintenance_token(:install_options, 'upgrade') { super }
  end

  # The package type calls this without an argument; install passes 'downgrade' for the audit message.
  def uninstall(operation = 'uninstall')
    with_maintenance_token(:uninstall_options, operation) { super() }
  end

  private

  # The falcon_maintenance_token resource whose prior_to includes this package, or nil.
  def maintenance_token_resource
    catalog = resource.catalog
    return nil if catalog.nil?

    catalog.resources.find { |r| r.type == :falcon_maintenance_token && r.guards?(resource) }
  end

  # Runs the block with MAINTENANCE_TOKEN=<token> added to the resource's install_options or uninstall_options, if a
  # falcon_maintenance_token resource guards this package. Exit code 106 then means the sensor rejected the token.
  def with_maintenance_token(option_name, operation)
    token_resource = maintenance_token_resource
    return yield if token_resource.nil?

    label = FalconMaintenanceToken.mode_label(token_resource[:token])
    debug("Passing the maintenance token (#{label}) to the installer for #{operation}")
    token = token_resource.provider.token("#{resource} #{operation}")
    token = token.unwrap if token.respond_to?(:unwrap)

    begin
      with_option(option_name, { 'MAINTENANCE_TOKEN' => token }) { yield }
    rescue Puppet::Util::Windows::Error => e
      raise unless e.code == self.class::ERROR_MAINTENANCE_TOKEN_REJECTED

      raise Puppet::Error, FalconMaintenanceToken.rejected(label)
    end
  end

  # Adds option to the resource's install_options or uninstall_options for the duration of the block. The option is
  # appended to the existing value rather than assigned with it, because assigning munges the value again, and that
  # would quote options containing spaces a second time.
  def with_option(param, option)
    options = resource[param]
    if options
      options << option
    else
      resource[param] = [option]
    end
    yield
  ensure
    if options
      options.delete_if { |o| o.equal?(option) }
    elsif resource[param]
      resource.delete(param)
    end
  end

  # Fails before the sensor is removed for a downgrade if the installer isn't there.
  def check_source
    source = resource[:source]
    return if source.to_s.start_with?('http://', 'https://')
    return if source && Puppet::FileSystem.exist?(source)

    raise Puppet::Error, "The source does not exist: '#{source}'"
  end

  # True if every value is a plain dotted version such as 8.12.21607.0.
  def versions?(*values)
    values.all? { |v| v.is_a?(String) && v.match?(%r{\A\d+(\.\d+)*\z}) }
  end

  def downgrade?(current, desired)
    versions?(current, desired) && Gem::Version.new(desired) < Gem::Version.new(current)
  end
end

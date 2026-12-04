require_relative '../../puppet_x/maintenance_token'

Puppet::Type.type(:package).provide(:falcon_windows, parent: :windows, source: :windows) do
  desc <<-DESC
    Windows package provider for the CrowdStrike Falcon sensor. It is the `windows` provider with two additions:

    * A downgrade uninstalls the sensor and then installs the requested version, because the sensor installer refuses
      in-place downgrades. The host gets a new AID.
    * When a `falcon_maintenance_token` resource lists this package in its `prior_to`, `MAINTENANCE_TOKEN=<token>` is
      added to the installer's options for every run against an installed sensor (upgrade, downgrade and uninstall). A
      fresh install doesn't need a token, so none is revealed. Neither does a sensor without an AID, so `host` passes
      none then. While the command carries the token, Puppet logs it as [redacted].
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
      # Fails on a bad source before the sensor is removed.
      Puppet::Provider::Package::Windows::Package.installer_class(resource)
      debug("Downgrading from #{current} to #{desired}: uninstalling the sensor first")
      uninstall('downgrade')
      return super
    end

    with_maintenance_token('upgrade') { super }
  end

  # The package type calls this without an argument; install passes 'downgrade' for the audit message.
  def uninstall(operation = 'uninstall')
    with_maintenance_token(operation) { super() }
  end

  # The windows provider builds the installer and uninstaller commands from these.
  def install_options
    add_maintenance_token(super)
  end

  def uninstall_options
    add_maintenance_token(super)
  end

  private

  # The falcon_maintenance_token resource whose prior_to includes this package, or nil.
  def maintenance_token_resource
    catalog = resource.catalog
    return nil if catalog.nil?

    catalog.resources.find { |r| r.type == :falcon_maintenance_token && r.guards?(resource) }
  end

  # Runs the block with MAINTENANCE_TOKEN=<token> added to the installer options, if a falcon_maintenance_token
  # resource guards this package. Exit code 106 then means the sensor rejected the token.
  def with_maintenance_token(operation)
    token_resource = maintenance_token_resource
    return yield if token_resource.nil?

    # host needs the AID to reveal the token. A sensor without one never registered, so no policy protects it.
    if token_resource[:token] == 'host' && !FalconMaintenanceToken.aid_set?
      debug("The sensor has no AID (not registered); running the #{operation} without a maintenance token")
      return yield
    end

    label = FalconMaintenanceToken.mode_label(token_resource[:token])
    debug("Passing the maintenance token (#{label}) to the installer for #{operation}")
    @maintenance_token = token_resource.token("#{resource} #{operation}")

    begin
      yield
    rescue Puppet::Util::Windows::Error => e
      raise unless e.code == self.class::ERROR_MAINTENANCE_TOKEN_REJECTED

      raise Puppet::Error, FalconMaintenanceToken.rejected(label)
    ensure
      @maintenance_token = nil
    end
  end

  # Appends MAINTENANCE_TOKEN=<token> to the joined options while with_maintenance_token runs.
  def add_maintenance_token(options)
    return options if @maintenance_token.nil?

    Array(options) + ["MAINTENANCE_TOKEN=#{@maintenance_token}"]
  end

  # The windows provider runs the installer and uninstaller through this. While the command carries the token,
  # Puppet logs it as [redacted].
  def execute(command, options = {})
    options = options.merge(sensitive: true) unless @maintenance_token.nil?
    super(command, options)
  end

  # True if every value is a plain dotted version such as 8.12.21607.0.
  def versions?(*values)
    values.all? { |v| v.is_a?(String) && v.match?(%r{\A\d+(\.\d+)*\z}) }
  end

  def downgrade?(current, desired)
    versions?(current, desired) && Gem::Version.new(desired) < Gem::Version.new(current)
  end
end

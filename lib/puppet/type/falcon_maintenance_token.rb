require_relative '../puppet_x/maintenance_token'

Puppet::Type.newtype(:falcon_maintenance_token) do
  @doc = <<-DOC
    @summary Applies a Falcon maintenance token before changes to the resources in prior_to.

    On Linux the token is applied with falconctl only when one of the prior_to resources has a pending change
    and the sensor's maintenance protection is armed. A valid token leaves the sensor unarmed until its next restart.

    On Windows this resource only supplies the token to the falcon_windows package provider.

    The token is only revealed from the Falcon API when it is actually needed, never during a noop run.
  DOC

  newparam(:name) do
    isnamevar
    desc 'The name of the resource.'
  end

  newparam(:token) do
    desc "The maintenance token, or 'host' to reveal the host's token or 'bulk' to reveal the bulk maintenance token from the Falcon API."
    sensitive true

    validate do |value|
      value = value.unwrap if value.respond_to?(:unwrap)
      raise ArgumentError, 'token must be a non-empty String' unless value.is_a?(String) && !value.empty?
    end

    munge do |value|
      value.respond_to?(:unwrap) ? value.unwrap : value
    end
  end

  newparam(:prior_to) do
    desc 'Resource references that must not change while the sensor is armed. The token is applied before them when any has a pending change.'

    munge do |values|
      values = [values] unless values.is_a?(Array)
      values
    end
  end

  newparam(:bearer_token) do
    desc "The Falcon API bearer token. Required when token is 'host' or 'bulk'."
    sensitive true
  end

  newparam(:falcon_cloud) do
    desc "The Falcon API cloud host, for example api.crowdstrike.com. Required when token is 'host' or 'bulk'."

    validate do |value|
      raise ArgumentError, 'falcon_cloud must be a String' unless value.is_a?(String)
    end
  end

  newparam(:proxy_host) do
    desc 'The proxy host to use for the Falcon API.'
  end

  newparam(:proxy_port) do
    desc 'The proxy port to use for the Falcon API.'

    munge do |value|
      (value.is_a?(String) && value.match?(%r{\A\d+\z})) ? Integer(value) : value
    end
  end

  newproperty(:unlocked) do
    desc 'Internal: whether the sensor is unlocked for the pending prior_to changes. Do not set it.'

    newvalues(:true)
    defaultto :true

    # insync? asks the sensor and the prior_to resources, so corrective-change detection must not call it again.
    self.idempotent = false

    # There is no current state to read; whether a change is needed is decided by insync?.
    def retrieve
      :true
    end

    def insync?(_is)
      !provider.unlock_needed?
    end

    def sync
      provider.unlock
    end

    def change_to_s(_currentvalue, _newvalue)
      "applied maintenance token before changes to #{resource.prior_to_refs}"
    end

    def is_to_s(_currentvalue) # rubocop:disable Naming/PredicateName
      'armed'
    end

    def should_to_s(_newvalue)
      'unlocked'
    end
  end

  validate do
    [:token, :prior_to].each do |param|
      raise Puppet::Error, "Required parameter missing: #{param}" if self[param].nil?
    end

    if FalconMaintenanceToken::KEYWORDS.include?(self[:token])
      [:bearer_token, :falcon_cloud].each do |param|
        value = self[param]
        value = value.unwrap if value.respond_to?(:unwrap)
        raise Puppet::Error, "token '#{self[:token]}' requires #{param}" if value.nil? || value.to_s.empty?
      end
    end
  end

  # Resolves every prior_to entry to its catalog resource and copies its tags,
  # so a run limited with --tags still evaluates this resource before its targets.
  def pre_run_check
    prior_to = parameter(:prior_to)
    prior_to.value = prior_to.value.map do |ref|
      target = prior_to_resource(ref, catalog)
      raise Puppet::Error, "prior_to #{ref} is not in the catalog" unless target

      tag(*target.tags)
      target
    end
  end

  # Orders this resource before every prior_to target.
  def autobefore(rel_catalog = nil)
    rel_catalog ||= catalog
    reqs = super

    self[:prior_to].each do |ref|
      target = prior_to_resource(ref, rel_catalog)
      reqs << Puppet::Relationship.new(self, target) if target
    end

    reqs
  end

  # True if other is one of the prior_to resources, for example Package[falcon].
  def guards?(other)
    self[:prior_to].any? { |ref| ref.to_s == other.to_s }
  end

  # The prior_to entries as a comma-separated reference string, for example 'Package[falcon], Falconctl[falcon]'.
  def prior_to_refs
    self[:prior_to].map(&:to_s).join(', ')
  end

  # Returns the plain-String token, revealing it from the Falcon API at most once per resource per run.
  # - context - free text for the audit message.
  def token(context)
    @resolved_token ||= FalconMaintenanceToken.resolve(self[:token], api_opts, context)
  end

  # Options for FalconMaintenanceToken.resolve.
  def api_opts
    {
      bearer_token: self[:bearer_token],
      falcon_cloud: self[:falcon_cloud],
      proxy_host: self[:proxy_host],
      proxy_port: self[:proxy_port],
    }
  end

  private

  # The resource in rel_catalog for a prior_to entry, or nil if it isn't there.
  def prior_to_resource(ref, rel_catalog)
    ref.is_a?(Puppet::Type) ? ref : rel_catalog.resource(ref.to_s)
  end

  # token and bearer_token are marked sensitive by `sensitive true`. Drop them from the list Puppet warns about,
  # because Puppet can't redact parameters automatically. https://tickets.puppetlabs.com/browse/PUP-10950
  def set_sensitive_parameters(sensitive_parameters)
    super(sensitive_parameters - [:token, :bearer_token])
  end
end

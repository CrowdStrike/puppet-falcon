# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'puppet/type/falcon_maintenance_token'

describe Puppet::Type.type(:falcon_maintenance_token) do
  let(:dir) { Dir.mktmpdir }
  let(:catalog) { Puppet::Resource::Catalog.new }
  let(:file_a) { Puppet::Type.type(:file).new(path: File.join(dir, 'a'), ensure: :file) }
  let(:file_b) { Puppet::Type.type(:file).new(path: File.join(dir, 'b'), ensure: :file) }
  let(:base_params) { { name: 'falcon package', token: 'LITERAL-TOKEN', prior_to: [file_a] } }
  let(:logs) { [] }

  before(:each) do
    described_class.provider(:linux).token_applied = false
  end

  after(:each) do
    described_class.provider(:linux).token_applied = false
    FileUtils.rm_rf(dir)
  end

  def build(params = {})
    described_class.new(base_params.merge(params))
  end

  def add_to_catalog(*resources)
    resources.each { |r| catalog.add_resource(r) }
  end

  it 'loads' do
    expect(described_class).not_to be_nil
  end

  describe 'parameters' do
    [:name, :token, :prior_to, :bearer_token, :falcon_cloud, :proxy_host, :proxy_port].each do |param|
      it "has a #{param} parameter" do
        expect(described_class.validparameter?(param)).to be(true)
      end
    end

    it 'has an unlocked property' do
      expect(described_class.validproperty?(:unlocked)).to be_truthy
    end

    it 'uses name as the namevar' do
      expect(described_class.key_attributes).to eq([:name])
    end

    it 'munges a single prior_to into an Array' do
      expect(build(prior_to: file_a)[:prior_to]).to eq([file_a])
    end

    it 'munges a numeric String proxy_port into an Integer' do
      expect(build(proxy_port: '8080')[:proxy_port]).to eq(8080)
    end

    it 'defaults unlocked to true' do
      expect(build[:unlocked]).to eq(:true)
    end
  end

  describe 'validation' do
    it 'requires token' do
      expect { described_class.new(name: 'x', prior_to: [file_a]) }.to raise_error(Puppet::Error, %r{Required parameter missing: token})
    end

    it 'requires prior_to' do
      expect { described_class.new(name: 'x', token: 'LITERAL-TOKEN') }.to raise_error(Puppet::Error, %r{Required parameter missing: prior_to})
    end

    it 'rejects an empty token' do
      expect { build(token: '') }.to raise_error(Puppet::Error, %r{token must be a non-empty String})
    end

    it 'rejects a non-String token without echoing it' do
      expect { build(token: 12_345) }.to raise_error(Puppet::Error) { |e|
        expect(e.message).to match(%r{token must be a non-empty String})
        expect(e.message).not_to include('12345')
      }
    end

    it 'does not require bearer_token or falcon_cloud for a literal token' do
      expect { build }.not_to raise_error
    end

    ['host', 'bulk'].each do |keyword|
      it "requires bearer_token for #{keyword}" do
        expect { build(token: keyword, falcon_cloud: 'api.crowdstrike.com') }.to raise_error(Puppet::Error, %r{token '#{keyword}' requires bearer_token})
      end

      it "requires falcon_cloud for #{keyword}" do
        expect { build(token: keyword, bearer_token: 'BEARER') }.to raise_error(Puppet::Error, %r{token '#{keyword}' requires falcon_cloud})
      end

      it "accepts #{keyword} with bearer_token and falcon_cloud" do
        expect { build(token: keyword, bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com') }.not_to raise_error
      end
    end

    it 'accepts a Sensitive bearer_token for a keyword' do
      bearer = Puppet::Pops::Types::PSensitiveType::Sensitive.new('BEARER')

      expect { build(token: 'host', bearer_token: bearer, falcon_cloud: 'api.crowdstrike.com') }.not_to raise_error
    end

    it 'rejects an empty Sensitive bearer_token for a keyword' do
      bearer = Puppet::Pops::Types::PSensitiveType::Sensitive.new('')

      expect { build(token: 'host', bearer_token: bearer, falcon_cloud: 'api.crowdstrike.com') }.to raise_error(Puppet::Error, %r{token 'host' requires bearer_token})
    end
  end

  describe 'sensitive parameters' do
    def from_catalog_resource(sensitive)
      res = Puppet::Resource.new('Falcon_maintenance_token', 'falcon package', parameters: {
                                   token: 'host', bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com', prior_to: ["File[#{File.join(dir, 'a')}]"]
                                 })
      res.sensitive_parameters = sensitive
      Puppet::Util::Log.with_destination(Puppet::Test::LogCollector.new(logs)) do
        described_class.new(res)
      end
    end

    it 'marks token and bearer_token sensitive without a redaction warning' do
      resource = from_catalog_resource([:token, :bearer_token])

      expect(resource.parameter(:token).sensitive).to be(true)
      expect(resource.parameter(:bearer_token).sensitive).to be(true)
      expect(logs.map(&:message).grep(%r{cannot be automatically redacted|Unable to mark})).to be_empty
    end

    it 'marks token and bearer_token sensitive when passed as plain values' do
      resource = from_catalog_resource([])

      expect(resource.parameter(:token).sensitive).to be(true)
      expect(resource.parameter(:bearer_token).sensitive).to be(true)
    end

    it 'does not mark other parameters sensitive' do
      resource = from_catalog_resource([:token, :bearer_token])

      expect(resource.parameter(:falcon_cloud).sensitive).to be_falsey
    end
  end

  describe '#pre_run_check' do
    it 'resolves references to catalog resources' do
      resource = build(prior_to: [Puppet::Resource.new('File', file_a[:path]), "File[#{file_b[:path]}]"])
      add_to_catalog(file_a, file_b, resource)

      resource.pre_run_check

      expect(resource[:prior_to]).to eq([file_a, file_b])
      expect(resource[:prior_to]).to all(be_a(Puppet::Type))
    end

    it 'raises for a reference that is not in the catalog' do
      resource = build(prior_to: [Puppet::Resource.new('File', file_a[:path]), 'Package[falcon]'])
      add_to_catalog(file_a, resource)

      expect { resource.pre_run_check }.to raise_error(Puppet::Error, 'prior_to Package[falcon] is not in the catalog')
    end

    it "copies every target's tags" do
      file_a.tag('falcon::install', 'package_tag')
      file_b.tag('config_tag')
      resource = build(prior_to: [Puppet::Resource.new('File', file_a[:path]), file_b])
      add_to_catalog(file_a, file_b, resource)
      expect(resource).not_to be_tagged('package_tag')

      resource.pre_run_check

      expect(resource).to be_tagged('package_tag')
      expect(resource).to be_tagged('config_tag')
      expect(resource).to be_tagged('falcon::install')
      expect(resource).to be_tagged('install')
      expect(resource).to be_tagged('falcon_maintenance_token')
    end
  end

  describe '#autobefore' do
    it 'adds an edge to every prior_to target' do
      resource = build(prior_to: [file_a, "File[#{file_b[:path]}]"])
      add_to_catalog(file_a, file_b, resource)

      edges = resource.autobefore(catalog)

      expect(edges.map { |e| [e.source, e.target] }).to contain_exactly([resource, file_a], [resource, file_b])
    end

    it 'orders the resource before its targets in the relationship graph' do
      resource = build(prior_to: [file_a, file_b])
      add_to_catalog(file_a, file_b, resource)

      graph = catalog.relationship_graph
      expect(graph.edges_between(resource, file_a)).not_to be_empty
      expect(graph.edges_between(resource, file_b)).not_to be_empty
      expect(graph.edges_between(file_a, resource)).to be_empty
    end

    it 'skips targets missing from the catalog' do
      resource = build(prior_to: ['Package[falcon]'])
      add_to_catalog(resource)

      expect(resource.autobefore(catalog)).to be_empty
    end
  end

  describe '#guards?' do
    let(:package) { Puppet::Type.type(:package).new(title: 'falcon', name: 'falcon-sensor') }

    it 'is true for a prior_to resource' do
      expect(build(prior_to: [Puppet::Resource.new('Package', 'falcon')]).guards?(package)).to be(true)
    end

    it 'is true for a resolved prior_to resource' do
      expect(build(prior_to: [package]).guards?(package)).to be(true)
    end

    it 'is false for other resources' do
      expect(build(prior_to: [file_a]).guards?(package)).to be(false)
    end
  end

  describe '#prior_to_refs' do
    it 'returns the references as one string' do
      expect(build(prior_to: [file_a, 'Package[falcon]']).prior_to_refs).to eq("File[#{file_a[:path]}], Package[falcon]")
    end
  end

  describe '#token' do
    let(:resource) { build(token: 'host', bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com') }

    it 'resolves the token once across several calls' do
      expect(FalconMaintenanceToken).to receive(:resolve).once.with('host', resource.api_opts, 'ctx').and_return('REVEALED')

      expect(resource.token('ctx')).to eq('REVEALED')
      expect(resource.token('ctx')).to eq('REVEALED')
      expect(resource.token('other')).to eq('REVEALED')
    end
  end

  describe '#api_opts' do
    it 'builds the options from the parameters' do
      resource = build(token: 'bulk', bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com', proxy_host: 'proxy.example.com', proxy_port: 8080)

      expect(resource.api_opts).to eq(bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com', proxy_host: 'proxy.example.com', proxy_port: 8080)
    end
  end

  describe 'unlocked' do
    let(:resource) { build }
    let(:property) { resource.property(:unlocked) }

    it 'retrieves true' do
      expect(property.retrieve).to eq(:true)
    end

    it 'is not idempotent' do
      expect(described_class.attrclass(:unlocked).idempotent).to be(false)
      expect(property).not_to be_idempotent
    end

    it 'does not check sync again when calculating a corrective change' do
      event = property.event(previous_value: :true)
      expect(resource.provider).not_to receive(:unlock_needed?)

      event.calculate_corrective_change(:true)

      expect(event.corrective_change).to be(false)
    end

    it 'is out of sync when the provider needs an unlock' do
      allow(resource.provider).to receive(:unlock_needed?).and_return(true)

      expect(property.insync?(:true)).to be(false)
    end

    it 'is in sync when the provider does not need an unlock' do
      allow(resource.provider).to receive(:unlock_needed?).and_return(false)

      expect(property.insync?(:true)).to be(true)
    end

    it 'syncs by unlocking' do
      expect(resource.provider).to receive(:unlock)

      property.sync
    end

    it 'never resolves the token when checking sync' do
      allow(resource.provider).to receive(:unlock_needed?).and_return(true)
      expect(FalconMaintenanceToken).not_to receive(:resolve)

      property.insync?(:true)
      resource.retrieve
    end

    it 'describes the change' do
      resource = build(prior_to: [file_a, 'Package[falcon]'])

      expect(resource.property(:unlocked).change_to_s(:true, :true)).to eq("applied maintenance token before changes to File[#{file_a[:path]}], Package[falcon]")
    end
  end

  describe 'in a transaction' do
    let(:events) { [] }
    let(:resource) { build(token: 'host', bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com', prior_to: [Puppet::Resource.new('File', file_a[:path])]) }

    before(:each) do
      catalog.host_config = false
      add_to_catalog(resource, file_a)
      allow(FalconMaintenanceToken).to receive(:sensor_installed?).and_return(true)
      allow(FalconMaintenanceToken).to receive(:aid_set?).and_return(true)
      allow(FalconMaintenanceToken).to receive(:protection_status).and_return(enabled: true, armed: true)
      allow(FalconMaintenanceToken).to receive(:resolve) do
        events << :resolve
        'REVEALED'
      end
      allow(FalconMaintenanceToken).to receive(:apply_token) do |value, label|
        events << [:apply_token, value, label, File.exist?(file_a[:path])]
      end
    end

    it 'applies the token once, before the prior_to change' do
      catalog.apply

      expect(events).to eq([:resolve, [:apply_token, 'REVEALED', 'host', false]])
      expect(File.exist?(file_a[:path])).to be(true)
    end

    it 'does nothing when the prior_to resource is in sync' do
      File.write(file_a[:path], '')

      catalog.apply

      expect(events).to be_empty
    end

    it 'does nothing when the sensor is not armed' do
      allow(FalconMaintenanceToken).to receive(:protection_status).and_return(enabled: true, armed: false)

      catalog.apply

      expect(events).to be_empty
      expect(File.exist?(file_a[:path])).to be(true)
    end

    it 'skips the prior_to change when the token fails' do
      allow(FalconMaintenanceToken).to receive(:apply_token).and_raise(Puppet::Error, FalconMaintenanceToken.rejected('host'))

      catalog.apply

      expect(File.exist?(file_a[:path])).to be(false)
    end

    # Noop, tags and persistence only apply to a host catalog, which needs a writable vardir.
    def use_host_catalog
      vardir = File.join(dir, 'var')
      FileUtils.mkdir_p(File.join(vardir, 'state'))
      Puppet[:vardir] = vardir
      catalog.host_config = true
    end

    context 'with noop' do
      before(:each) do
        use_host_catalog
        Puppet[:noop] = true
      end

      it 'never reveals or applies the token' do
        expect(resource).to be_noop

        catalog.apply

        expect(events).to be_empty
        expect(File.exist?(file_a[:path])).to be(false)
      end
    end

    context 'with tags' do
      before(:each) do
        use_host_catalog
      end

      it "evaluates the token resource when the run is limited to the target's tags" do
        file_a.tag('falcon_package')

        catalog.apply(tags: 'falcon_package')

        expect(events).to eq([:resolve, [:apply_token, 'REVEALED', 'host', false]])
        expect(File.exist?(file_a[:path])).to be(true)
      end
    end

    context 'with a transaction store' do
      before(:each) do
        use_host_catalog
        # Puppet only keeps the transaction store, and so calculates corrective changes, in agent mode.
        allow(Puppet.run_mode).to receive(:name).and_return(:agent)
      end

      it 'checks sync once per run' do
        calls = 0
        allow(resource.provider).to receive(:unlock_needed?).and_wrap_original do |original|
          calls += 1
          original.call
        end
        catalog.apply
        FileUtils.rm_f(file_a[:path])
        calls = 0

        catalog.apply

        expect(calls).to eq(1)
        expect(events.count { |e| e.is_a?(Array) }).to eq(2)
      end
    end
  end

  describe 'on a fresh install, when the prior_to provider only becomes suitable mid-run' do
    let(:falconctl_path) { '/opt/CrowdStrike/falconctl' }
    let(:fake) { File.join(dir, 'falconctl') }
    let(:calls_log) { File.join(dir, 'calls.log') }
    let(:protection_status) do
      'if [ -f "$dir/unarmed" ]; then echo "Maintenance Protection: Enabled=True Armed=False."; else echo "Maintenance Protection: Enabled=True Armed=True."; fi'
    end
    let(:aid) { %q(echo 'aid="73f084be408d47ea934e5477303d3c9c".') }
    let(:cid) { %q(echo 'cid="0000".') }
    # A fake falconctl that keeps the armed state in a file and logs every call except the token.
    let(:script) do
      <<~SCRIPT
        #!/bin/sh
        dir=$(dirname "$0")
        case "$*" in
          *--maintenance-token=*) touch "$dir/unarmed"; echo "Token validation successful"; exit 0 ;;
        esac
        echo "$*" >> "$dir/calls.log"
        case "$*" in
          "-g --protection-status") #{protection_status} ;;
          "-g --aid") #{aid} ;;
          "-g --cid") #{cid} ;;
        esac
      SCRIPT
    end
    let(:installer) { Puppet::Type.type(:file).new(path: fake, ensure: :file, content: script, mode: '0755') }
    let(:falconctl) { Puppet::Type.type(:falconctl).new(name: 'falcon', cid: 'ABCD') }
    let(:resource) do
      build(name: 'falcon config', prior_to: [Puppet::Resource.new('Falconctl', 'falcon')], require: Puppet::Resource.new('File', fake))
    end

    before(:each) do
      Puppet::Type.type(:falconctl).instance_variable_set(:@defaultprovider, nil)
      # Make /opt/CrowdStrike/falconctl resolve to the fake once the File resource has written it.
      allow(FileTest).to receive(:file?).and_call_original
      allow(FileTest).to receive(:file?).with(falconctl_path) { File.exist?(fake) }
      allow(FileTest).to receive(:executable?).and_call_original
      allow(FileTest).to receive(:executable?).with(falconctl_path) { File.executable?(fake) }
      allow(Puppet::Util).to receive(:which).and_call_original
      allow(Puppet::Util).to receive(:which).with(falconctl_path) { File.executable?(fake) ? fake : nil }
      stub_const('FalconMaintenanceToken::FALCONCTL', fake)
      allow(FalconMaintenanceToken).to receive(:pause)
      catalog.host_config = false
    end

    after(:each) do
      Puppet::Type.type(:falconctl).instance_variable_set(:@defaultprovider, nil)
    end

    it 'has no Falconctl provider when the catalog is converted' do
      expect(falconctl.provider).to be_nil
    end

    it 'applies the token, then changes Falconctl' do
      add_to_catalog(installer, resource, falconctl)

      transaction = catalog.apply
      statuses = transaction.report.resource_statuses

      expect(statuses[resource.ref]).not_to be_failed
      expect(statuses[resource.ref]).to be_changed
      expect(statuses[falconctl.ref]).not_to be_failed
      expect(statuses[falconctl.ref]).to be_changed
      expect(File.read(calls_log).lines.map(&:strip)).to include('-g --protection-status', '-sf --cid=ABCD')
      expect(transaction.report.logs.map(&:message)).to include(FalconMaintenanceToken::STILL_UNARMED)
    end

    context 'when the sensor is not registered and its status is unparseable' do
      let(:protection_status) { 'echo "Error: sensor not ready"' }
      let(:aid) { "echo 'aid is not set.'; exit 255" }
      let(:cid) { "echo 'cid is not set.'; exit 255" }
      let(:resource) do
        build(name: 'falcon config', token: 'host', bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com',
              prior_to: [Puppet::Resource.new('Falconctl', 'falcon')], require: Puppet::Resource.new('File', fake))
      end

      it 'skips the token without waiting or revealing, and Falconctl changes' do
        expect(FalconMaintenanceToken).not_to receive(:pause)
        expect(FalconMaintenanceToken).not_to receive(:resolve)
        expect(FalconApi).not_to receive(:new)
        add_to_catalog(installer, resource, falconctl)

        transaction = catalog.apply
        statuses = transaction.report.resource_statuses

        expect(statuses[resource.ref]).not_to be_failed
        expect(statuses[resource.ref]).not_to be_changed
        expect(statuses[falconctl.ref]).not_to be_failed
        expect(statuses[falconctl.ref]).to be_changed
        calls = File.read(calls_log).lines.map(&:strip)
        expect(calls).to include('-g --aid', '-sf --cid=ABCD')
        expect(calls).not_to include('-g --protection-status')
        expect(File.exist?(File.join(dir, 'unarmed'))).to be(false)
      end
    end

    it 'treats Falconctl as unchanged when falconctl never appears' do
      installer[:path] = File.join(dir, 'elsewhere')
      add_to_catalog(installer, resource, falconctl)
      resource[:require] = Puppet::Resource.new('File', installer[:path])

      transaction = catalog.apply

      expect(transaction.report.resource_statuses[resource.ref]).not_to be_failed
      expect(transaction.report.resource_statuses[resource.ref]).not_to be_changed
      expect(File.exist?(calls_log)).to be(false)
    end
  end
end

# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'puppet/puppet_x/maintenance_token'

describe FalconMaintenanceToken do # rubocop:disable RSpec/FilePath
  let(:falconctl) { '/opt/CrowdStrike/falconctl' }
  let(:token) { 'TOKEN-SHOULD-NOT-LEAK' }
  let(:unlock_cmd) { [falconctl, '-s', '-f', "--maintenance-token=#{token}"] }
  let(:status_cmd) { [falconctl, '-g', '--protection-status'] }
  let(:sensitive_opts) { { sensitive: true, failonfail: false, combine: true } }
  let(:plain_opts) { { failonfail: false, combine: true } }

  def output(text)
    Puppet::Util::Execution::ProcessOutput.new(text, 0)
  end

  def stub_unlock(*texts)
    allow(Puppet::Util::Execution).to receive(:execute).with(unlock_cmd, **sensitive_opts).and_return(*texts.map { |t| output(t) })
  end

  def stub_status(text)
    allow(Puppet::Util::Execution).to receive(:execute).with(status_cmd, **plain_opts).and_return(output(text))
  end

  describe 'constants' do
    it 'defines the keywords' do
      expect(described_class::KEYWORDS).to eq(['host', 'bulk'])
    end

    it 'defines the falconctl path' do
      expect(described_class::FALCONCTL).to eq(falconctl)
    end

    it 'defines the not running message' do
      expect(described_class::NOT_RUNNING).to eq('Falcon sensor is not running; cannot apply the maintenance token (waited 60 seconds).')
    end

    it 'defines the still unarmed message' do
      expect(described_class::STILL_UNARMED).to eq('Falcon sensor is still unarmed after applying the maintenance token; it re-arms when the sensor restarts.')
    end
  end

  describe '.mode_label' do
    it 'returns host for host' do
      expect(described_class.mode_label('host')).to eq('host')
    end

    it 'returns bulk for bulk' do
      expect(described_class.mode_label('bulk')).to eq('bulk')
    end

    it 'never returns a literal value' do
      expect(described_class.mode_label(token)).to eq('literal token')
    end
  end

  describe '.rejected' do
    it 'returns the rejected message with the label' do
      expect(described_class.rejected('host')).to eq(
        'maintenance_token (host) was rejected by the sensor. In bulk maintenance mode only the bulk token is accepted; ' \
        "otherwise only the host's own token works. A policy change can take 30 minutes or more to reach the sensor.",
      )
    end
  end

  describe '.audit_message' do
    around(:each) do |example|
      certname = Puppet[:certname]
      Puppet[:certname] = 'agent.example.com'
      example.run
      Puppet[:certname] = certname
    end

    it 'includes the certname and context' do
      expect(described_class.audit_message('Package[falcon]')).to eq('puppet-falcon agent.example.com: Package[falcon]')
    end
  end

  describe '.resolve' do
    let(:api) { instance_double(FalconApi) }
    let(:api_opts) { { bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com', proxy_host: 'proxy.example.com', proxy_port: 8080 } }
    let(:revealed) { Puppet::Pops::Types::PSensitiveType::Sensitive.new('REVEALED') }

    around(:each) do |example|
      certname = Puppet[:certname]
      Puppet[:certname] = 'agent.example.com'
      example.run
      Puppet[:certname] = certname
    end

    it 'reveals the token by AID for host' do
      allow(described_class).to receive(:current_aid).and_return('73f084be408d47ea934e5477303d3c9c')
      expect(FalconApi).to receive(:new)
        .with(falcon_cloud: 'api.crowdstrike.com', bearer_token: 'BEARER', proxy_host: 'proxy.example.com', proxy_port: 8080)
        .and_return(api)
      expect(api).to receive(:reveal_uninstall_token)
        .with('73f084be408d47ea934e5477303d3c9c', 'puppet-falcon agent.example.com: Package[falcon]')
        .and_return(revealed)

      expect(described_class.resolve('host', api_opts, 'Package[falcon]')).to eq('REVEALED')
    end

    it 'reveals the bulk token with MAINTENANCE for bulk' do
      expect(described_class).not_to receive(:current_aid)
      expect(FalconApi).to receive(:new).and_return(api)
      expect(api).to receive(:reveal_uninstall_token).with('MAINTENANCE', 'puppet-falcon agent.example.com: Falconctl[falcon]').and_return(revealed)

      expect(described_class.resolve('bulk', api_opts, 'Falconctl[falcon]')).to eq('REVEALED')
    end

    it 'returns a literal token without calling the API' do
      expect(FalconApi).not_to receive(:new)
      expect(described_class).not_to receive(:current_aid)

      expect(described_class.resolve(token, api_opts, 'Package[falcon]')).to eq(token)
    end
  end

  describe '.current_aid' do
    context 'on Linux' do
      let(:aid_cmd) { [falconctl, '-g', '--aid'] }

      before(:each) do
        allow(Puppet::Util::Platform).to receive(:windows?).and_return(false)
      end

      it 'parses the AID' do
        allow(Puppet::Util::Execution).to receive(:execute).with(aid_cmd, **plain_opts).and_return(output("aid=\"73f084be408d47ea934e5477303d3c9c\".\n"))

        expect(described_class.current_aid).to eq('73f084be408d47ea934e5477303d3c9c')
      end

      it 'raises when the AID is not set' do
        allow(Puppet::Util::Execution).to receive(:execute).with(aid_cmd, **plain_opts).and_return(output("aid is not set.\n"))

        expect { described_class.current_aid }.to raise_error(Puppet::Error, %r{Unable to determine the Falcon sensor AID})
      end

      it 'raises on unparseable output' do
        allow(Puppet::Util::Execution).to receive(:execute).with(aid_cmd, **plain_opts).and_return(output('something unexpected'))

        expect { described_class.current_aid }.to raise_error(Puppet::Error, %r{Unable to determine the Falcon sensor AID})
      end
    end

    context 'on Windows' do
      let(:registry_error) { Class.new(StandardError) }
      # Win32::Registry can't be loaded on Linux, so these doubles can't be verified.
      let(:hklm) { double('HKEY_LOCAL_MACHINE') } # rubocop:disable RSpec/VerifiedDoubles
      let(:reg) { double('registry key') } # rubocop:disable RSpec/VerifiedDoubles
      let(:primary) { 'SYSTEM\CrowdStrike\{9b03c1d9-3138-44ed-9fae-d9f4c034b88d}\{16e0423f-7058-48c9-a204-725362b67639}\Default' }
      let(:fallback) { 'SYSTEM\CurrentControlSet\Services\CSAgent\Sim' }

      before(:each) do
        allow(Puppet::Util::Platform).to receive(:windows?).and_return(true)
        allow(described_class).to receive(:require).with('win32/registry').and_return(true)
        stub_const('Win32::Registry::Error', registry_error)
        stub_const('Win32::Registry::HKEY_LOCAL_MACHINE', hklm)
        allow(reg).to receive(:read).with('AG').and_return([3, ['73f084be408d47ea934e5477303d3c9c'].pack('H*')])
      end

      it 'reads the AID from the first registry path' do
        allow(hklm).to receive(:open).with(primary).and_yield(reg)

        expect(described_class.current_aid).to eq('73f084be408d47ea934e5477303d3c9c')
      end

      it 'falls back to the second registry path' do
        allow(hklm).to receive(:open).with(primary).and_raise(registry_error)
        allow(hklm).to receive(:open).with(fallback).and_yield(reg)

        expect(described_class.current_aid).to eq('73f084be408d47ea934e5477303d3c9c')
      end

      it 'raises when neither registry path exists' do
        allow(hklm).to receive(:open).and_raise(registry_error)

        expect { described_class.current_aid }.to raise_error(Puppet::Error, %r{Unable to determine the Falcon sensor AID})
      end
    end
  end

  describe '.aid_set?' do
    let(:aid_cmd) { [falconctl, '-g', '--aid'] }

    before(:each) do
      allow(Puppet::Util::Platform).to receive(:windows?).and_return(false)
    end

    it 'reads the registry on Windows' do
      allow(Puppet::Util::Platform).to receive(:windows?).and_return(true)
      expect(described_class).to receive(:windows_aid).and_return(nil)
      expect(Puppet::Util::Execution).not_to receive(:execute)

      expect(described_class.aid_set?).to be(false)
    end

    it 'is true when falconctl reports an AID' do
      allow(Puppet::Util::Execution).to receive(:execute).with(aid_cmd, **plain_opts).and_return(output("aid=\"73f084be408d47ea934e5477303d3c9c\".\n"))

      expect(described_class.aid_set?).to be(true)
    end

    it 'is false when the AID is not set' do
      allow(Puppet::Util::Execution).to receive(:execute).with(aid_cmd, **plain_opts).and_return(Puppet::Util::Execution::ProcessOutput.new("aid is not set.\n", 255))

      expect(described_class.aid_set?).to be(false)
    end

    it 'is false for unparseable output' do
      allow(Puppet::Util::Execution).to receive(:execute).with(aid_cmd, **plain_opts).and_return(output('something unexpected'))

      expect(described_class.aid_set?).to be(false)
    end

    it 'is false instead of raising when falconctl cannot run' do
      allow(Puppet::Util::Execution).to receive(:execute).with(aid_cmd, **plain_opts).and_raise(Errno::ENOENT)

      expect(described_class.aid_set?).to be(false)
    end
  end

  describe '.sensor_installed?' do
    it 'checks for falconctl' do
      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with(falconctl).and_return(true)

      expect(described_class.sensor_installed?).to be(true)
    end

    it 'is false without falconctl' do
      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with(falconctl).and_return(false)

      expect(described_class.sensor_installed?).to be(false)
    end
  end

  describe '.protection_status' do
    {
      "Maintenance Protection: Enabled=True Armed=True.\n" => { enabled: true, armed: true },
      "Maintenance Protection: Enabled=True Armed=False.\n" => { enabled: true, armed: false },
      "Maintenance Protection: Enabled=False Armed=False.\n" => { enabled: false, armed: false },
    }.each do |text, expected|
      it "parses #{text.strip}" do
        stub_status(text)

        expect(described_class.protection_status).to eq(expected)
      end
    end

    it 'returns nil for unparseable output' do
      stub_status('falconctl: unknown option --protection-status')

      expect(described_class.protection_status).to be_nil
    end

    it 'returns nil when only one field parses' do
      stub_status('Enabled=True')

      expect(described_class.protection_status).to be_nil
    end
  end

  describe '.wait_for_protection_status' do
    let(:armed) { { enabled: true, armed: true } }

    it 'returns the status without waiting when it parses' do
      expect(described_class).to receive(:protection_status).once.and_return(armed)
      expect(described_class).not_to receive(:pause)

      expect(described_class.wait_for_protection_status).to eq(armed)
    end

    it 'polls until the status parses' do
      expect(described_class).to receive(:protection_status).exactly(3).times.and_return(nil, nil, armed)
      expect(described_class).to receive(:pause).with(5).twice

      expect(described_class.wait_for_protection_status).to eq(armed)
    end

    it 'polls every 5 seconds for 60 seconds, then returns nil when the status never parses' do
      expect(described_class).to receive(:protection_status).exactly(13).times.and_return(nil)
      expect(described_class).to receive(:pause).with(5).exactly(12).times

      expect(described_class.wait_for_protection_status).to be_nil
    end
  end

  describe '.apply_token' do
    before(:each) do
      allow(described_class).to receive(:pause)
    end

    it 'runs the unlock command with sensitive: true' do
      stub_status('Maintenance Protection: Enabled=True Armed=False.')
      expect(Puppet::Util::Execution).to receive(:execute).with(unlock_cmd, sensitive: true, failonfail: false, combine: true).and_return(output(''))

      described_class.apply_token(token, 'host')
    end

    it 'succeeds when the sensor is no longer armed' do
      stub_unlock('')
      stub_status('Maintenance Protection: Enabled=True Armed=False.')

      expect { described_class.apply_token(token, 'host') }.not_to raise_error
    end

    it 'raises the rejected message when the token is rejected' do
      stub_unlock('Token validation unsuccessful')
      stub_status('Maintenance Protection: Enabled=True Armed=True.')

      expect { described_class.apply_token(token, 'bulk') }.to raise_error(Puppet::Error, described_class.rejected('bulk'))
    end

    it 'succeeds when protection is disabled' do
      stub_unlock('Cannot accept input when protection is disabled')
      stub_status('Maintenance Protection: Enabled=False Armed=True.')

      expect { described_class.apply_token(token, 'host') }.not_to raise_error
    end

    it 'retries while the sensor is not running, then succeeds' do
      not_running = output('Could not open uninstall token file')
      stub_status('Maintenance Protection: Enabled=True Armed=False.')
      expect(Puppet::Util::Execution).to receive(:execute).with(unlock_cmd, **sensitive_opts).exactly(3).times.and_return(not_running, not_running, output(''))
      expect(described_class).to receive(:pause).with(5).twice

      described_class.apply_token(token, 'host')
    end

    it 'raises NOT_RUNNING when the sensor does not start within 60 seconds' do
      stub_unlock('Could not open uninstall token file')
      expect(described_class).to receive(:pause).with(5).exactly(12).times
      expect(described_class).not_to receive(:protection_status)

      expect { described_class.apply_token(token, 'host') }.to raise_error(Puppet::Error, described_class::NOT_RUNNING)
    end

    it 'raises a generic message with the token redacted when still armed' do
      stub_unlock("unexpected failure for --maintenance-token=#{token}\n")
      stub_status('Maintenance Protection: Enabled=True Armed=True.')

      expect { described_class.apply_token(token, 'literal token') }.to raise_error(Puppet::Error) { |e|
        expect(e.message).to eq('Failed to apply maintenance token: the sensor is still armed. falconctl said: unexpected failure for --maintenance-token=<REDACTED>')
      }
    end

    it 'raises the generic message when the status is unparseable' do
      stub_unlock('odd output')
      stub_status('garbage')

      expect { described_class.apply_token(token, 'host') }.to raise_error(Puppet::Error, %r{the sensor is still armed. falconctl said: odd output})
    end

    it 'succeeds when falconctl accepted the token and the status is unparseable' do
      stub_unlock("Token validation successful\n")
      stub_status('garbage')

      expect { described_class.apply_token(token, 'host') }.not_to raise_error
    end

    it 'raises the generic message when falconctl accepted the token but the status is still armed' do
      stub_unlock('Token validation successful')
      stub_status('Maintenance Protection: Enabled=True Armed=True.')

      expect { described_class.apply_token(token, 'host') }.to raise_error(Puppet::Error, %r{the sensor is still armed. falconctl said: Token validation successful})
    end

    it 'raises the rejected message, not success, for an unsuccessful validation with an unparseable status' do
      stub_unlock('Token validation unsuccessful')
      stub_status('garbage')

      expect { described_class.apply_token(token, 'host') }.to raise_error(Puppet::Error, described_class.rejected('host'))
    end

    it 'uses Kernel.sleep for pause' do
      allow(described_class).to receive(:pause).and_call_original
      expect(Kernel).to receive(:sleep).with(5)

      described_class.pause(5)
    end
  end

  describe '.pending_change?' do
    let(:catalog) { Puppet::Resource::Catalog.new }
    let(:dir) { Dir.mktmpdir }
    let(:existing) { File.join(dir, 'existing') }
    let(:missing) { File.join(dir, 'missing') }

    before(:each) do
      File.write(existing, 'content')
    end

    after(:each) do
      FileUtils.rm_rf(dir)
    end

    def file(params)
      Puppet::Type.type(:file).new(params).tap { |r| catalog.add_resource(r) }
    end

    it 'is false when every resource is in sync' do
      resources = [file(path: existing, ensure: :file, content: 'content')]

      expect(described_class.pending_change?(resources)).to be(false)
    end

    it 'is true when a resource needs creating' do
      resources = [file(path: existing, ensure: :file), file(path: missing, ensure: :file)]

      expect(described_class.pending_change?(resources)).to be(true)
    end

    it 'is true when a property is out of sync' do
      resources = [file(path: existing, ensure: :file, content: 'different')]

      expect(described_class.pending_change?(resources)).to be(true)
    end

    it 'is true when a present resource should be absent' do
      resources = [file(path: existing, ensure: :absent)]

      expect(described_class.pending_change?(resources)).to be(true)
    end

    it 'is false when a resource should be absent and is absent, even with other properties set' do
      resources = [file(path: missing, ensure: :absent, mode: '0644')]

      expect(described_class.pending_change?(resources)).to be(false)
    end

    it 'is false for no resources' do
      expect(described_class.pending_change?([])).to be(false)
    end

    it 'treats a resource without a suitable provider as unchanged' do
      # falconctl is not installed here, so Falconctl has no suitable provider, as on a fresh install.
      falconctl = Puppet::Type.type(:falconctl).new(name: 'falcon', cid: 'ABCD')
      catalog.add_resource(falconctl)
      expect(falconctl).not_to receive(:retrieve_resource)

      expect(described_class.pending_change?([falconctl])).to be(false)
    end

    it 'still checks the other resources when one has no suitable provider' do
      falconctl = Puppet::Type.type(:falconctl).new(name: 'falcon', cid: 'ABCD')
      catalog.add_resource(falconctl)

      expect(described_class.pending_change?([falconctl, file(path: missing, ensure: :file)])).to be(true)
    end

    it 'treats a resource with noop set as unchanged' do
      noop_file = file(path: missing, ensure: :file, noop: true)
      expect(noop_file).not_to receive(:retrieve_resource)

      expect(described_class.pending_change?([noop_file])).to be(false)
    end

    context 'when the whole run is noop' do
      around(:each) do |example|
        noop = Puppet[:noop]
        Puppet[:noop] = true
        example.run
        Puppet[:noop] = noop
      end

      it 'still counts the change, so the noop run reports the token' do
        expect(described_class.pending_change?([file(path: missing, ensure: :file)])).to be(true)
      end
    end
  end

  describe 'token leaks' do
    let(:logs) { [] }
    let(:dir) { Dir.mktmpdir }
    let(:fake_falconctl) { File.join(dir, 'falconctl') }
    let!(:log_level) { Puppet::Util::Log.level }

    # Writes a fake falconctl that prints its arguments, including the token, after the given unlock output.
    def fake_sensor(unlock_output, status = 'Maintenance Protection: Enabled=True Armed=True.')
      File.write(fake_falconctl, <<~SCRIPT)
        #!/bin/sh
        case "$*" in
          *--protection-status*) echo "#{status}" ;;
          *--aid*) echo 'aid="73f084be408d47ea934e5477303d3c9c".' ;;
          *--maintenance-token=*) echo "#{unlock_output} $*" ;;
        esac
      SCRIPT
      File.chmod(0o755, fake_falconctl)
    end

    # Runs the block with every log level captured and returns the error it raised.
    def capture
      Puppet::Util::Log.with_destination(Puppet::Test::LogCollector.new(logs)) do
        yield
      rescue StandardError => e
        e
      end
    end

    before(:each) do
      Puppet::Util::Log.level = :debug
      stub_const('FalconMaintenanceToken::FALCONCTL', fake_falconctl)
      allow(described_class).to receive(:pause)
    end

    after(:each) do
      Puppet::Util::Log.level = log_level
      FileUtils.rm_rf(dir)
    end

    {
      'rejected' => ['Token validation unsuccessful', %r{was rejected by the sensor}],
      'generic' => ['Something unexpected', %r{the sensor is still armed}],
      'not running' => ['Could not open uninstall token file', %r{Falcon sensor is not running}],
    }.each do |name, (unlock_output, message)|
      it "does not leak the token in the #{name} path" do
        fake_sensor(unlock_output)

        error = capture { described_class.apply_token(token, 'literal token') }

        expect(error).to be_a(Puppet::Error)
        expect(error.message).to match(message)
        expect(error.message).not_to include(token)
        expect(logs).not_to be_empty
        logs.each { |log| expect(log.message).not_to include(token) }
      end
    end

    it 'does not leak the token through a provider unlock' do
      fake_sensor('Token validation unsuccessful')
      catalog = Puppet::Resource::Catalog.new
      target = Puppet::Type.type(:file).new(path: File.join(dir, 'missing'), ensure: :file)
      catalog.add_resource(target)
      resource = Puppet::Type.type(:falcon_maintenance_token).new(name: 'falcon package', token: token, prior_to: [target])
      catalog.add_resource(resource)
      provider = Puppet::Type.type(:falcon_maintenance_token).provider(:linux).new(resource)
      allow(described_class).to receive(:sensor_installed?).and_return(true)

      error = capture do
        provider.unlock if provider.unlock_needed?
      end

      expect(error).to be_a(Puppet::Error)
      expect(error.message).to eq(described_class.rejected('literal token'))
      logs.each { |log| expect(log.message).not_to include(token) }
    end
  end
end

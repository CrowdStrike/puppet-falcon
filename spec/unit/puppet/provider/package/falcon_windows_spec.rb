# frozen_string_literal: true

require 'spec_helper'
require 'puppet/provider/package/falcon_windows'

# Follows Puppet's spec/unit/provider/package/windows_spec.rb: Puppet::Util::Execution and the registry are stubbed,
# so these examples also run on non-Windows hosts.
describe Puppet::Type.type(:package).provider(:falcon_windows) do
  let(:windows_provider) { Puppet::Type.type(:package).provider(:windows) }
  let(:token) { 'TOKEN-0123456789abcdef' }
  let(:token_value) { 'host' }
  let(:rejected_message) { 'maintenance_token (host) was rejected by the sensor.' }

  let(:source) { 'C:\Windows\Temp\WindowsSensor.exe' }
  let(:working_dir) { File.dirname(source) }
  let(:ensure_value) { '8.12.21607.0' }
  let(:installed_version) { '8.11.21510.0' }
  let(:resource_install_options) { ['/install', '/quiet', '/norestart', { 'CID' => 'ABC123-01' }] }
  let(:resource) do
    Puppet::Type.type(:package).new(
      title: 'falcon',
      name: 'CrowdStrike Windows Sensor',
      provider: :falcon_windows,
      ensure: ensure_value,
      source: source,
      install_options: resource_install_options,
      uninstall_options: ['/quiet'],
    )
  end

  let(:install_command) { 'C:\Windows\Temp\WindowsSensor.exe /install /quiet /norestart CID=ABC123-01' }
  let(:install_options) { { failonfail: false, combine: true, cwd: working_dir, suppress_window: true } }
  let(:uninstall_string) { '"C:\ProgramData\Package Cache\{1a2b3c4d-0000-4000-8000-000000000000}\WindowsSensor.exe" /uninstall' }
  let(:uninstall_command) { "#{uninstall_string} /quiet" }
  let(:uninstall_options) { { failonfail: false, combine: true, suppress_window: true } }
  # While the command carries the token, Puppet logs it as [redacted].
  let(:token_install_options) { install_options.merge(sensitive: true) }
  let(:token_uninstall_options) { uninstall_options.merge(sensitive: true) }

  # The provider as prefetch leaves it when the sensor is installed.
  let(:installed_package) { Puppet::Provider::Package::Windows::ExePackage.new('CrowdStrike Windows Sensor', installed_version, uninstall_string) }
  let(:provider) do
    prov = described_class.new(name: 'CrowdStrike Windows Sensor', ensure: installed_version, provider: :windows)
    prov.package = installed_package
    resource.provider = prov
    prov
  end

  let(:catalog) { Puppet::Resource::Catalog.new }
  let(:token_resource) { instance_double('Puppet::Type::Falcon_maintenance_token', type: :falcon_maintenance_token, token: token) }
  let(:other_token_resource) { instance_double('Puppet::Type::Falcon_maintenance_token', type: :falcon_maintenance_token) }

  def output(status)
    Puppet::Util::Execution::ProcessOutput.new('', status)
  end

  def link_token_resource
    allow(catalog).to receive(:resources).and_return([other_token_resource, resource, token_resource])
  end

  # Puppet::Util::Windows::Error is only loaded on Windows; the windows provider raises it for failed exit codes.
  def stub_windows_error
    return if defined?(Puppet::Util::Windows::Error)

    error = Class.new(Puppet::Error) do
      attr_reader :code

      def initialize(message, code)
        super("#{message}: #{code}")
        @code = code
      end
    end
    stub_const('Puppet::Util::Windows::Error', error)
  end

  before(:each) do
    stub_windows_error
    catalog.add_resource(resource)

    allow(token_resource).to receive(:[]).with(:token).and_return(token_value)
    allow(token_resource).to receive(:guards?) { |other| other.to_s == 'Package[falcon]' }
    allow(other_token_resource).to receive(:guards?).and_return(false)

    allow(FalconMaintenanceToken).to receive(:aid_set?).and_return(true)
    allow(FalconMaintenanceToken).to receive(:mode_label).with(token_value).and_return('host')
    allow(FalconMaintenanceToken).to receive(:rejected).with('host').and_return(rejected_message)

    allow(Puppet::FileSystem).to receive(:exist?).and_call_original
    allow(Puppet::FileSystem).to receive(:exist?).with(source).and_return(true)
    allow(Puppet::FileSystem).to receive(:exist?).with(working_dir).and_return(true)

    # Make sure nothing is ever executed or read from the registry.
    allow(Puppet::Util::Execution).to receive(:execute).and_raise('unexpected execute')
    allow(Puppet::Provider::Package::Windows::Package).to receive(:each).and_raise('unexpected registry read')
  end

  describe 'provider definition' do
    [:installable, :uninstallable, :install_options, :uninstall_options, :versionable].each do |feature|
      it "has the #{feature} feature" do
        expect(described_class.feature?(feature)).to be(true)
        expect(provider.public_send("#{feature}?")).to be(true)
      end
    end

    it 'has the same features as the windows provider' do
      expect(described_class.features).to eq(windows_provider.features)
    end

    it 'inherits from the windows provider' do
      expect(described_class.superclass).to eq(windows_provider)
      expect(described_class.source).to eq(:windows)
    end

    it 'overrides only install, uninstall and their options' do
      expect(described_class.public_instance_methods(false)).to contain_exactly(:install, :uninstall, :install_options, :uninstall_options)
      expect(described_class.singleton_methods(false)).not_to include(:post_resource_eval)
    end

    it 'is confined like the windows provider and is never the default' do
      facter = Puppet.runtime[:facter]
      allow(facter).to receive(:value).and_call_original

      allow(facter).to receive(:value).with(satisfy { |n| n.to_s == 'os.name' }).and_return('windows')
      expect(described_class).to be_suitable
      expect(described_class).not_to be_default

      allow(facter).to receive(:value).with(satisfy { |n| n.to_s == 'os.name' }).and_return('RedHat')
      expect(described_class).not_to be_suitable
      expect(windows_provider).not_to be_suitable
    end
  end

  context 'without a linked falcon_maintenance_token' do
    before(:each) do
      allow(catalog).to receive(:resources).and_return([other_token_resource, resource])
    end

    it 'installs with the windows provider command and options' do
      expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).and_return(output(0))
      expect(token_resource).not_to receive(:token)

      provider.install
    end

    it 'uninstalls with the windows provider command and options' do
      resource[:ensure] = :absent
      expect(Puppet::Util::Execution).to receive(:execute).with(uninstall_command, uninstall_options).and_return(output(0))

      provider.uninstall
    end

    it 'installs like the windows provider when the resource is not in a catalog' do
      resource.catalog = nil
      expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).and_return(output(0))

      provider.install
    end

    context 'on a downgrade' do
      let(:ensure_value) { '8.10.20000.0' }

      it 'uninstalls, then installs' do
        expect(Puppet::Util::Execution).to receive(:execute).with(uninstall_command, uninstall_options).ordered.and_return(output(0))
        expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).ordered.and_return(output(0))
        expect(token_resource).not_to receive(:token)

        provider.install
      end
    end

    it 'leaves exit code 106 to the windows provider' do
      expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).and_return(output(106))
      expect(FalconMaintenanceToken).not_to receive(:rejected)

      expect { provider.install }.to raise_error(Puppet::Util::Windows::Error) { |e| expect(e.code).to eq(106) }
    end
  end

  context 'with a linked falcon_maintenance_token' do
    before(:each) { link_token_resource }

    context 'on a fresh install' do
      let(:provider) { resource.provider }

      [nil, :absent, :purged].each do |current|
        it "does not reveal or pass the token when the current ensure is #{current.inspect}" do
          allow(provider).to receive(:properties).and_return(ensure: current)
          expect(token_resource).not_to receive(:token)
          expect(FalconMaintenanceToken).not_to receive(:mode_label)
          expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).and_return(output(0))

          provider.install
        end
      end

      it 'does not reveal the token when the registry has no sensor' do
        expect(Puppet::Provider::Package::Windows::Package).to receive(:find).and_return(nil)
        expect(token_resource).not_to receive(:token)
        expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).and_return(output(0))

        provider.install
      end
    end

    context 'on an upgrade' do
      it 'adds the token to the installer options' do
        expect(token_resource).to receive(:token).with('Package[falcon] upgrade').once.and_return(token)
        expect(Puppet::Util::Execution).to receive(:execute)
          .with("#{install_command} MAINTENANCE_TOKEN=#{token}", token_install_options)
          .once.and_return(output(0))

        provider.install
      end

      it 'passes no token and reveals nothing when the sensor has no AID' do
        allow(FalconMaintenanceToken).to receive(:aid_set?).and_return(false)
        expect(token_resource).not_to receive(:token)
        expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).once.and_return(output(0))

        provider.install
      end

      context 'with bulk' do
        let(:token_value) { 'bulk' }

        it 'passes the token without checking the AID' do
          expect(FalconMaintenanceToken).not_to receive(:aid_set?)
          expect(token_resource).to receive(:token).with('Package[falcon] upgrade').once.and_return(token)
          expect(Puppet::Util::Execution).to receive(:execute)
            .with("#{install_command} MAINTENANCE_TOKEN=#{token}", token_install_options)
            .once.and_return(output(0))

          provider.install
        end
      end

      it 'leaves install_options unchanged' do
        allow(Puppet::Util::Execution).to receive(:execute).and_return(output(0))
        before = resource[:install_options].dup

        provider.install

        expect(resource[:install_options]).to eq(before)
      end

      it 'leaves install_options unchanged after a failure' do
        allow(Puppet::Util::Execution).to receive(:execute).and_return(output(1603))
        before = resource[:install_options].dup

        expect { provider.install }.to raise_error(Puppet::Util::Windows::Error)
        expect(resource[:install_options]).to eq(before)
      end

      context 'when the installed version is unknown' do
        let(:installed_version) { :installed }

        it 'passes the token' do
          expect(token_resource).to receive(:token).with('Package[falcon] upgrade').and_return(token)
          expect(Puppet::Util::Execution).to receive(:execute).with("#{install_command} MAINTENANCE_TOKEN=#{token}", token_install_options).and_return(output(0))

          provider.install
        end
      end

      context 'with spaces in the source and options' do
        let(:source) { 'C:\Falcon Installers\WindowsSensor.exe' }
        let(:resource_install_options) { ['/install', { 'GROUPING_TAGS' => 'a b' }, 'LOG="C:\a b.log"'] }

        it 'quotes them once' do
          expect(Puppet::Util::Execution).to receive(:execute)
            .with(%q("C:\Falcon Installers\WindowsSensor.exe" /install GROUPING_TAGS="a b" "LOG=\"C:\a b.log\"" ) + "MAINTENANCE_TOKEN=#{token}", token_install_options)
            .and_return(output(0))

          provider.install
        end
      end

      context 'without install_options' do
        let(:resource_install_options) { nil }
        let(:resource) do
          Puppet::Type.type(:package).new(title: 'falcon', name: 'CrowdStrike Windows Sensor', provider: :falcon_windows, ensure: ensure_value, source: source)
        end

        it 'passes only the token and leaves install_options unset' do
          expect(Puppet::Util::Execution).to receive(:execute).with("#{source} MAINTENANCE_TOKEN=#{token}", token_install_options).and_return(output(0))

          provider.install

          expect(resource[:install_options]).to be_nil
        end
      end
    end

    context 'on a downgrade' do
      let(:ensure_value) { '8.10.20000.0' }
      let(:installed_version) { '8.11.21510.0' }

      it 'uninstalls with the token, then installs without it' do
        expect(token_resource).to receive(:token).with('Package[falcon] downgrade').once.and_return(token)
        expect(Puppet::Util::Execution).to receive(:execute)
          .with("#{uninstall_command} MAINTENANCE_TOKEN=#{token}", token_uninstall_options)
          .ordered.and_return(output(0))
        expect(Puppet::Util::Execution).to receive(:execute)
          .with(install_command, install_options)
          .ordered.and_return(output(0))

        provider.install
        expect(resource[:uninstall_options]).to eq(['/quiet'])
      end

      [['8.10.20000', '8.11.21510.0'], ['8.10.20000.0', '8.11.21510'], ['8.9.17000', '8.11.21510']].each do |desired, current|
        context "from #{current} to #{desired}" do
          let(:ensure_value) { desired }
          let(:installed_version) { current }

          it 'compares the versions numerically' do
            expect(Puppet::Util::Execution).to receive(:execute)
              .with("#{uninstall_command} MAINTENANCE_TOKEN=#{token}", token_uninstall_options)
              .ordered.and_return(output(0))
            expect(Puppet::Util::Execution).to receive(:execute).with(install_command, install_options).ordered.and_return(output(0))

            provider.install
          end
        end
      end

      it 'does not install when the uninstall rejects the token' do
        expect(Puppet::Util::Execution).to receive(:execute).with(%r{/uninstall}, anything).once.and_return(output(106))

        expect { provider.install }.to raise_error(Puppet::Error, rejected_message)
      end

      it 'fails on a missing source before uninstalling or revealing the token' do
        allow(Puppet::FileSystem).to receive(:exist?).with(source).and_return(false)
        expect(token_resource).not_to receive(:token)
        expect(Puppet::Util::Execution).not_to receive(:execute)

        expect { provider.install }.to raise_error(Puppet::Error, "The source does not exist: '#{source}'")
      end

      context 'with a URL source' do
        let(:source) { 'https://example.com/WindowsSensor.exe' }

        it 'does not require the source to exist locally' do
          allow(Puppet::FileSystem).to receive(:exist?).with(source).and_return(false)
          expect(Puppet::Util::Execution).to receive(:execute).with(%r{/uninstall .*MAINTENANCE_TOKEN=}, anything).ordered.and_return(output(0))
          expect(Puppet::Provider::Package::Windows::ExePackage).to receive(:install_command).ordered.and_return('C:\Temp\x.exe')
          expect(Puppet::Util::Execution).to receive(:execute).with(%r{\AC:\\Temp\\x\.exe }, anything).ordered.and_return(output(0))

          provider.install
        end
      end

      context 'when the desired version is not a plain dotted version' do
        let(:ensure_value) { '8.10.0-20000' }

        it 'installs in place with the token' do
          expect(Puppet::Util::Execution).to receive(:execute).with("#{install_command} MAINTENANCE_TOKEN=#{token}", token_install_options).once.and_return(output(0))

          provider.install
        end
      end
    end

    context 'on uninstall' do
      before(:each) { resource[:ensure] = :absent }

      it 'adds the token to the uninstaller options' do
        expect(token_resource).to receive(:token).with('Package[falcon] uninstall').once.and_return(token)
        expect(Puppet::Util::Execution).to receive(:execute)
          .with("#{uninstall_command} MAINTENANCE_TOKEN=#{token}", token_uninstall_options)
          .once.and_return(output(0))

        provider.uninstall
        expect(resource[:uninstall_options]).to eq(['/quiet'])
      end

      it 'uninstalls without the token when the sensor has no AID' do
        allow(FalconMaintenanceToken).to receive(:aid_set?).and_return(false)
        expect(token_resource).not_to receive(:token)
        expect(Puppet::Util::Execution).to receive(:execute).with(uninstall_command, uninstall_options).once.and_return(output(0))

        provider.uninstall
      end

      it 'raises the rejected message on exit 106' do
        expect(Puppet::Util::Execution).to receive(:execute).and_return(output(106))

        expect { provider.uninstall }.to raise_error(Puppet::Error, rejected_message)
      end

      {
        3010 => 'The package uninstalled successfully, but the system must be rebooted.',
        1641 => 'The package uninstalled successfully and the system is rebooting now.',
      }.each do |status, warning|
        it "keeps the windows provider warning on exit #{status}" do
          expect(Puppet::Util::Execution).to receive(:execute).and_return(output(status))
          expect(provider).to receive(:warning).with(warning)

          provider.uninstall
        end
      end
    end

    describe 'exit codes' do
      it 'raises the rejected message with the mode label on exit 106' do
        expect(Puppet::Util::Execution).to receive(:execute).and_return(output(106))
        expect(FalconMaintenanceToken).to receive(:mode_label).with(token_value).and_return('host')
        expect(FalconMaintenanceToken).to receive(:rejected).with('host').and_return(rejected_message)

        expect { provider.install }.to raise_error(Puppet::Error, rejected_message) { |e| expect(e.message).not_to include(token) }
      end

      it 'does not warn on exit 0' do
        expect(Puppet::Util::Execution).to receive(:execute).and_return(output(0))
        expect(provider).not_to receive(:warning)

        provider.install
      end

      it 'warns that a reboot is required on exit 3010' do
        expect(Puppet::Util::Execution).to receive(:execute).and_return(output(3010))
        expect(provider).to receive(:warning).with('The package installed successfully, but the system must be rebooted.')

        provider.install
      end

      it 'passes other codes through from the windows provider' do
        expect(Puppet::Util::Execution).to receive(:execute).and_return(output(1603))
        expect(FalconMaintenanceToken).not_to receive(:rejected)

        expect { provider.install }.to raise_error(Puppet::Util::Windows::Error) { |e| expect(e.code).to eq(1603) }
      end
    end
  end
end

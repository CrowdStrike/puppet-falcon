# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'puppet/type/falcon_maintenance_token'
require 'puppet/provider/falcon_maintenance_token/linux'

describe Puppet::Type.type(:falcon_maintenance_token).provider(:linux) do
  let(:dir) { Dir.mktmpdir }
  let(:target) { Puppet::Type.type(:file).new(path: File.join(dir, 'a'), ensure: :file) }
  let(:token) { 'host' }
  let(:resource) do
    Puppet::Type.type(:falcon_maintenance_token).new(
      name: 'falcon package', token: token, prior_to: [target, 'Package[falcon]'],
      bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com', proxy_host: 'proxy.example.com', proxy_port: 8080
    )
  end
  let(:provider) { described_class.new(resource) }

  before(:each) do
    described_class.token_applied = false
    allow(FalconMaintenanceToken).to receive(:pause)
  end

  after(:each) do
    described_class.token_applied = false
    FileUtils.rm_rf(dir)
  end

  def stub_kernel(kernel)
    allow(Puppet.runtime[:facter]).to receive(:value).and_call_original
    allow(Puppet.runtime[:facter]).to receive(:value).with(:kernel).and_return(kernel)
  end

  it 'is the default for Linux' do
    stub_kernel('Linux')

    expect(described_class).to be_default
  end

  it 'is not the default for windows' do
    stub_kernel('windows')

    expect(described_class).not_to be_default
  end

  describe '#unlock_needed?' do
    before(:each) do
      allow(FalconMaintenanceToken).to receive(:pending_change?).and_return(true)
      allow(FalconMaintenanceToken).to receive(:sensor_installed?).and_return(true)
      allow(FalconMaintenanceToken).to receive(:aid_set?).and_return(true)
      allow(FalconMaintenanceToken).to receive(:protection_status).and_return(enabled: true, armed: true)
      expect(FalconMaintenanceToken).not_to receive(:resolve)
      expect(FalconApi).not_to receive(:new)
    end

    it 'is true when there is a pending change and the sensor is installed, enabled and armed' do
      expect(FalconMaintenanceToken).to receive(:pending_change?).with(resource[:prior_to]).and_return(true)

      expect(provider.unlock_needed?).to be(true)
    end

    it 'stops when nothing is pending' do
      allow(FalconMaintenanceToken).to receive(:pending_change?).and_return(false)
      expect(FalconMaintenanceToken).not_to receive(:sensor_installed?)
      expect(FalconMaintenanceToken).not_to receive(:protection_status)

      expect(provider.unlock_needed?).to be(false)
    end

    it 'stops when the sensor is not installed' do
      allow(FalconMaintenanceToken).to receive(:sensor_installed?).and_return(false)
      expect(FalconMaintenanceToken).not_to receive(:aid_set?)
      expect(FalconMaintenanceToken).not_to receive(:protection_status)

      expect(provider.unlock_needed?).to be(false)
    end

    it 'stops without waiting when the sensor has no AID' do
      allow(FalconMaintenanceToken).to receive(:aid_set?).and_return(false)
      expect(FalconMaintenanceToken).not_to receive(:wait_for_protection_status)
      expect(FalconMaintenanceToken).not_to receive(:protection_status)
      expect(FalconMaintenanceToken).not_to receive(:pause)
      allow(Puppet).to receive(:debug)
      expect(Puppet).to receive(:debug).with(%r{sensor has no AID \(not registered\); no protection policy can be active})

      expect(provider.unlock_needed?).to be(false)
    end

    [
      { enabled: true, armed: false },
      { enabled: false, armed: false },
      { enabled: false, armed: true },
    ].each do |status|
      it "is false when the protection status is #{status.inspect}" do
        allow(FalconMaintenanceToken).to receive(:protection_status).and_return(status)

        expect(provider.unlock_needed?).to be(false)
      end
    end

    it 'polls an unparseable status until it parses when the AID is set' do
      expect(FalconMaintenanceToken).to receive(:aid_set?).and_return(true)
      expect(FalconMaintenanceToken).to receive(:protection_status).exactly(3).times.and_return(nil, nil, enabled: true, armed: false)
      expect(FalconMaintenanceToken).to receive(:pause).with(5).twice

      expect(provider.unlock_needed?).to be(false)
    end

    it 'is true when the AID is set and the status never parses, so apply_token reports the problem' do
      expect(FalconMaintenanceToken).to receive(:aid_set?).and_return(true)
      expect(FalconMaintenanceToken).to receive(:protection_status).exactly(13).times.and_return(nil)
      expect(FalconMaintenanceToken).to receive(:pause).with(5).exactly(12).times

      expect(provider.unlock_needed?).to be(true)
    end

    it 'checks in order' do
      expect(FalconMaintenanceToken).to receive(:pending_change?).ordered.and_return(true)
      expect(FalconMaintenanceToken).to receive(:sensor_installed?).ordered.and_return(true)
      expect(FalconMaintenanceToken).to receive(:aid_set?).ordered.and_return(true)
      expect(FalconMaintenanceToken).to receive(:protection_status).ordered.and_return(enabled: true, armed: true)

      provider.unlock_needed?
    end
  end

  describe '#token' do
    it 'resolves the token once across several calls' do
      expect(FalconMaintenanceToken).to receive(:resolve).once.with('host', resource.api_opts, 'ctx').and_return('REVEALED')

      expect(provider.token('ctx')).to eq('REVEALED')
      expect(provider.token('ctx')).to eq('REVEALED')
      expect(provider.token('other')).to eq('REVEALED')
    end
  end

  describe '#unlock' do
    let(:refs) { "File[#{target[:path]}], Package[falcon]" }

    it 'applies the revealed token with the host label' do
      expect(FalconMaintenanceToken).to receive(:resolve).with('host', resource.api_opts, refs).and_return('REVEALED')
      expect(FalconMaintenanceToken).to receive(:apply_token).with('REVEALED', 'host')

      provider.unlock
    end

    it 'records that this run applied a token' do
      allow(FalconMaintenanceToken).to receive(:resolve).and_return('REVEALED')
      allow(FalconMaintenanceToken).to receive(:apply_token)

      provider.unlock

      expect(described_class.token_applied).to be(true)
    end

    it 'does not record a token that failed to apply' do
      allow(FalconMaintenanceToken).to receive(:resolve).and_return('REVEALED')
      allow(FalconMaintenanceToken).to receive(:apply_token).and_raise(Puppet::Error, FalconMaintenanceToken.rejected('host'))

      expect { provider.unlock }.to raise_error(Puppet::Error)
      expect(described_class.token_applied).to be(false)
    end

    context 'with bulk' do
      let(:token) { 'bulk' }

      it 'applies the revealed token with the bulk label' do
        allow(FalconMaintenanceToken).to receive(:resolve).and_return('REVEALED')
        expect(FalconMaintenanceToken).to receive(:apply_token).with('REVEALED', 'bulk')

        provider.unlock
      end
    end

    context 'with a literal token' do
      let(:token) { 'LITERAL-TOKEN' }

      it 'applies the literal token without calling the API' do
        expect(FalconApi).not_to receive(:new)
        expect(FalconMaintenanceToken).to receive(:apply_token).with('LITERAL-TOKEN', 'literal token')

        provider.unlock
      end
    end
  end

  describe '.post_resource_eval' do
    let(:message) { 'Falcon sensor is still unarmed after applying the maintenance token; it re-arms when the sensor restarts.' }
    let(:unarmed) { { enabled: true, armed: false } }
    let(:armed) { { enabled: true, armed: true } }

    before(:each) do
      described_class.token_applied = true
      allow(FalconMaintenanceToken).to receive(:sensor_installed?).and_return(true)
    end

    it 'does not read the status when the run removed the sensor' do
      allow(FalconMaintenanceToken).to receive(:sensor_installed?).and_return(false)
      expect(FalconMaintenanceToken).not_to receive(:protection_status)
      expect(Puppet).not_to receive(:warning)

      described_class.post_resource_eval

      expect(described_class.token_applied).to be(false)
    end

    it 'does not warn when the sensor re-arms during the wait' do
      expect(FalconMaintenanceToken).to receive(:protection_status).exactly(4).times.and_return(unarmed, unarmed, unarmed, armed)
      expect(FalconMaintenanceToken).to receive(:pause).with(5).exactly(3).times
      expect(Puppet).not_to receive(:warning)

      described_class.post_resource_eval

      expect(described_class.token_applied).to be(false)
    end

    it 'does not warn when protection is disabled during the wait' do
      expect(FalconMaintenanceToken).to receive(:protection_status).twice.and_return(unarmed, { enabled: false, armed: false })
      expect(FalconMaintenanceToken).to receive(:pause).with(5).once
      expect(Puppet).not_to receive(:warning)

      described_class.post_resource_eval
    end

    it 'warns after the timeout when the sensor never re-arms' do
      expect(FalconMaintenanceToken).to receive(:protection_status).exactly(13).times.and_return(unarmed)
      expect(FalconMaintenanceToken).to receive(:pause).with(5).exactly(12).times
      expect(Puppet).to receive(:warning).with(message).once

      described_class.post_resource_eval

      expect(described_class.token_applied).to be(false)
    end

    it 'logs a debug line when the wait starts' do
      allow(FalconMaintenanceToken).to receive(:protection_status).and_return(unarmed, armed)
      allow(Puppet).to receive(:debug)
      expect(Puppet).to receive(:debug).with('Falcon sensor is unarmed after applying the maintenance token; waiting up to 60 seconds for it to re-arm')

      described_class.post_resource_eval
    end

    it 'keeps waiting through an unparseable status and warns if it ends unarmed' do
      expect(FalconMaintenanceToken).to receive(:protection_status).exactly(13).times.and_return(unarmed, nil, nil, *Array.new(10, unarmed))
      expect(Puppet).to receive(:warning).with(message).once

      described_class.post_resource_eval
    end

    it 'does not warn when the status is unparseable at the end of the wait' do
      expect(FalconMaintenanceToken).to receive(:protection_status).exactly(13).times.and_return(unarmed, nil)
      expect(FalconMaintenanceToken).to receive(:pause).with(5).exactly(12).times
      expect(Puppet).not_to receive(:warning)

      described_class.post_resource_eval
    end

    [
      nil,
      { enabled: true, armed: true },
      { enabled: false, armed: false },
    ].each do |status|
      it "neither waits nor warns when the protection status is #{status.inspect}" do
        expect(FalconMaintenanceToken).to receive(:protection_status).once.and_return(status)
        expect(FalconMaintenanceToken).not_to receive(:pause)
        expect(Puppet).not_to receive(:warning)

        described_class.post_resource_eval

        expect(described_class.token_applied).to be(false)
      end
    end

    it 'does nothing when no token was applied' do
      described_class.token_applied = false
      expect(FalconMaintenanceToken).not_to receive(:protection_status)
      expect(Puppet).not_to receive(:warning)

      described_class.post_resource_eval
    end

    it 'warns only once per applied run' do
      allow(FalconMaintenanceToken).to receive(:protection_status).and_return(unarmed)
      expect(Puppet).to receive(:warning).with(message).once

      described_class.post_resource_eval
      described_class.post_resource_eval
    end
  end
end

# frozen_string_literal: true

require 'spec_helper'
require 'puppet/type/falcon_maintenance_token'
require 'puppet/provider/falcon_maintenance_token/windows'

describe Puppet::Type.type(:falcon_maintenance_token).provider(:windows) do
  let(:resource) do
    Puppet::Type.type(:falcon_maintenance_token).new(
      name: 'falcon package', token: 'host', prior_to: ['Package[falcon]'],
      bearer_token: 'BEARER', falcon_cloud: 'api.crowdstrike.com'
    )
  end
  let(:provider) { described_class.new(resource) }

  def stub_kernel(kernel)
    allow(Puppet.runtime[:facter]).to receive(:value).and_call_original
    allow(Puppet.runtime[:facter]).to receive(:value).with(:kernel).and_return(kernel)
  end

  it 'is the default for windows' do
    stub_kernel('windows')

    expect(described_class).to be_default
  end

  it 'is not the default for Linux' do
    stub_kernel('Linux')

    expect(described_class).not_to be_default
  end

  it 'never needs an unlock' do
    expect(FalconMaintenanceToken).not_to receive(:pending_change?)
    expect(FalconMaintenanceToken).not_to receive(:protection_status)

    expect(provider.unlock_needed?).to be(false)
  end

  it 'does nothing on unlock' do
    expect(FalconMaintenanceToken).not_to receive(:resolve)
    expect(FalconMaintenanceToken).not_to receive(:apply_token)
    expect(Puppet::Util::Execution).not_to receive(:execute)

    provider.unlock
  end

  it 'resolves the token once across several calls' do
    expect(FalconMaintenanceToken).to receive(:resolve).once.with('host', resource.api_opts, 'install').and_return('REVEALED')

    expect(provider.token('install')).to eq('REVEALED')
    expect(provider.token('install')).to eq('REVEALED')
    expect(provider.token('uninstall')).to eq('REVEALED')
  end
end

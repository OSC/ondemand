# frozen_string_literal: true

require_relative '../e2e/beaker_docker_platform'

RSpec.describe OodE2E::BeakerDockerPlatform do
  let(:driver) do
    base = Class.new do
      def get_container_image(_host)
        :original
      end

      def dockerfile_for(_host)
        raise NotImplementedError
      end

      def buildargs_for(_host)
        raise NotImplementedError
      end
    end
    Class.new(base) { prepend OodE2E::BeakerDockerPlatform }.new
  end

  it 'delegates to Beaker when no platform is requested' do
    expect(driver.get_container_image({})).to eq(:original)
  end

  it 'passes the requested platform to the Docker build' do
    host = { 'docker_platform' => 'linux/ppc64le' }
    driver.instance_variable_set(:@logger, double(debug: nil))
    allow(driver).to receive(:dockerfile_for).with(host).and_return('FROM ppc64le/almalinux:9')
    allow(driver).to receive(:buildargs_for).with(host).and_return({})
    expect(Docker::Image).to receive(:build).with('FROM ppc64le/almalinux:9',
      { rm: true, buildargs: {}, platform: 'linux/ppc64le' }).and_return(:image)
    expect(driver.get_container_image(host)).to eq(:image)
  end

  it 'rejects unsupported image modes' do
    ['dockerfile', 'use_image_as_is', 'use_image_entry_point'].each do |option|
      expect { driver.get_container_image('docker_platform' => 'linux/ppc64le', option => true) }
        .to raise_error(ArgumentError, /only supports/)
    end
  end
end

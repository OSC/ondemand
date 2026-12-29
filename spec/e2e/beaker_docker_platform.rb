# frozen_string_literal: true

require 'beaker'
require 'beaker/hypervisor/docker'
require 'docker'

# Helpers for the end-to-end tests that patch their test tooling.
module OodE2E
  # Pass explicit target platform through Beaker's generated image build.
  # The PowerPC image is built on an x86_64 host under QEMU. Load before
  # beaker-rspec provisions any containers.
  module BeakerDockerPlatform
    def get_container_image(host)
      platform = host['docker_platform'].to_s
      return super if platform.empty?

      if host['dockerfile'] || host['use_image_as_is'] || host['use_image_entry_point']
        raise ArgumentError,
              "docker_platform only supports Beaker's generated Dockerfile, not dockerfile, " \
              'use_image_as_is or use_image_entry_point'
      end

      @logger.debug("Creating image for #{platform}")
      ::Docker::Image.build(dockerfile_for(host), { rm: true, buildargs: buildargs_for(host), platform: platform })
    end
  end
end

Beaker::Docker.prepend(OodE2E::BeakerDockerPlatform)

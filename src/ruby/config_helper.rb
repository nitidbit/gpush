require "yaml"
require_relative "colors"
require_relative "git_helper"

module ConfigHelper
  CONFIG_NAMES = %w[gpushrc.yml gpushrc.yaml].freeze

  # The sections of commands a gpush run goes through, in order (cleanup,
  # which runs however gpush exits, isn't one of them)
  COMMAND_SECTIONS = %w[
    pre_run
    parallel_run
    post_run
    post_run_success
    post_run_failure
    post_push_success
    post_push_failure
  ].freeze

  KNOWN_TOP_LEVEL_KEYS = [
    *COMMAND_SECTIONS,
    "cleanup",
    "fail_fast",
    "fix",
    "get_specs",
    "gpush_changed_files",
    "gpush_version",
    "spinner",
    "success_emoji",
    "verbose",
    "worktree",
    "worktree_copy_gitignored",
  ].freeze

  class << self
    def config_file_path(config_file = nil)
      if config_file
        found_config_file = File.join(Dir.pwd, config_file)
        unless File.exist?(config_file)
          raise GpushError, "Config file not found: #{config_file}"
        end
      end

      looking_in_dir = Dir.pwd # Start in the current working directory.
      # Continue searching while no config file is found and we haven't reached the root.

      # Check each directory up to and including the root directory
      while !found_config_file && looking_in_dir != "" && looking_in_dir != "/"
        # Check for the config file in the current directory.
        config_name =
          CONFIG_NAMES.find do |path|
            File.exist?(File.join(looking_in_dir, path))
          end

        # If a config file is found, load and return it.
        found_config_file =
          File.join(looking_in_dir, config_name) if config_name
        # Construct the full path to the found config file.

        # Move up one directory level without changing the current working directory.
        looking_in_dir = File.dirname(looking_in_dir)
      end

      return found_config_file if found_config_file

      raise GpushError,
            "Config file not found (Looking for #{CONFIG_NAMES.join(" or ")})"
    end

    def display_config_file_path(config_file = nil)
      config_file_path(config_file).gsub(%r{^#{GitHelper.git_root_dir}/}, "")
    end

    def config_file_dir(config_file = nil)
      File.dirname(config_file_path(config_file))
    end

    def parse_config(config_file = nil, verbose: false, unknown_key_warn: false)
      full_path = config_file_path(config_file)
      if verbose
        puts "Using config file: #{display_config_file_path(config_file)}"
      end
      config = YAML.load_file full_path
      raise GpushError, "Configuration file is empty!" if config.empty?

      if unknown_key_warn
        reject_skip_key(config)
        validate_fail_fast(config)
        warn_if_any_top_level_keys_are_not_known(config)
      end
      config
    end

    private

    # Skipping is for one run; a skip: in the config would skip on every run
    def reject_skip_key(config)
      return unless config.key?("skip")

      raise GpushError,
            "'skip' can't be set in the config file. Use --skip=NAME on the command line to skip a command for one run."
    end

    # Only parallel_run runs its commands side by side, so only there can
    # one failure stop the others
    def validate_fail_fast(config)
      unless [nil, true, false].include?(config["fail_fast"])
        raise GpushError, "'fail_fast' must be true or false"
      end

      [*COMMAND_SECTIONS, "cleanup", "fix"].each do |section|
        commands = config[section]
        next unless commands.is_a?(Array)

        commands
          .grep(Hash)
          .each do |cmd|
            next unless cmd.key?("fail_fast")

            name = Command.name_of(cmd)
            if section != "parallel_run"
              raise GpushError,
                    "'fail_fast' is only allowed on parallel_run commands; found on '#{name}' in #{section}"
            end
            unless [true, false].include?(cmd["fail_fast"])
              raise GpushError, "'fail_fast' on '#{name}' must be true or false"
            end
          end
      end
    end

    def warn_if_any_top_level_keys_are_not_known(config)
      unknown_keys = config.keys.map(&:to_s) - KNOWN_TOP_LEVEL_KEYS
      unknown_keys.each do |key|
        puts ""
        puts "#{COLORS[:bold_red]}WARNING: Unknown config key '#{key}' in top-level config#{COLORS[:reset]}"
        puts "#{COLORS[:yellow]}This key will be ignored. Check gpushrc.yml for typos.#{COLORS[:reset]}"
        puts ""
      end
    end
  end
end

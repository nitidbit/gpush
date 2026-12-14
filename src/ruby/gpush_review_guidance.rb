# frozen_string_literal: true

require "open3"
require "pathname"
require "securerandom"
require_relative "git_helper"

# The committed CLAUDE.md and review guidance file, quoted for a review prompt.
module GpushReviewGuidance
  # Claude Code's own limit on nested CLAUDE.md @imports; also caps symlink
  # hops.
  MAX_IMPORT_DEPTH = 5

  class << self
    # Read from the commit, not the working tree: git never follows a symlink
    # out of the repo, and uncommitted local files stay out of the review.
    def quoted_files(guidance_file)
      tag = SecureRandom.hex(6)
      sections = [
        quoted(
          "CLAUDE.md",
          with_imports("CLAUDE.md"),
          "This repository's CLAUDE.md, for context",
          tag,
        ),
        quoted(
          guidance_file,
          committed_file(guidance_file),
          "Follow this repository's #{guidance_file}",
          tag,
        ),
      ].compact
      sections.join("\n\n") unless sections.empty?
    end

    private

    def quoted(name, text, intro, tag)
      return if text.nil? || text.strip.empty?

      <<~MD.strip
        #{intro}, quoted between the markers tagged #{tag}:

        ----- BEGIN #{name} #{tag} -----
        #{text.strip}
        ----- END #{name} #{tag} -----
      MD
    end

    # Expands "@path" import lines that point at committed files inside the
    # repo; any other import line is left as it is.
    def with_imports(path, depth = 0)
      text = committed_file(path)
      return text if text.nil? || depth >= MAX_IMPORT_DEPTH

      text.gsub(/^@(\S+)[ \t]*$/) do |line|
        target = repo_path(path, Regexp.last_match(1))
        (target && with_imports(target, depth + 1)) || line
      end
    end

    def repo_path(from, import)
      return if import.start_with?("/", "~")

      path = Pathname.new(File.dirname(from)).join(import).cleanpath.to_s
      path unless path == ".." || path.start_with?("../")
    end

    # Follows symlinks that stay inside the repo; git show prints a symlink's
    # target path, not the file it points to.
    def committed_file(path, hops = 0)
      text = git("show", "HEAD:#{path}") or return
      unless git("ls-tree", "HEAD", "--", path)&.start_with?("120000")
        return text
      end
      return if hops >= MAX_IMPORT_DEPTH

      target = repo_path(path, text.strip)
      committed_file(target, hops + 1) if target
    end

    def git(*)
      stdout, _stderr, status =
        Open3.capture3("git", *, chdir: GitHelper.git_root_dir)
      stdout.force_encoding(Encoding::UTF_8).scrub if status.success?
    end
  end
end

require "active_support"
require "active_support/core_ext/enumerable"
require "date"
require "faraday"
require "json"
require "fileutils"
require "yaml"
require "open-uri"
require "uri"
require "rubygems"

module GitHub
  class GitHubAdvisorySync
    # Sync makes sure there are rubysec advisories for all GitHub advisories
    # It writes a set of yaml files, one for each GitHub Advisory that
    # is not already present in this repo
    #
    # The min_year argument specifies the earliest year CVE to sync.
    # It is more important to sync the newer ones, so this allows the user to
    # control how old of CVEs the sync should pull over
    def self.sync(min_year: 2000, advisory_urls: nil, gem_name: nil)
      client = GraphQLAPIClient.new
      if advisory_urls
        gh_advisories = client.advisories_from_urls(advisory_urls)
      else
        gh_advisories = client.all_rubygem_advisories(gem_name: gem_name)
        # The year filter only applies to discovery mode, not explicit URLs.
        gh_advisories.select! { |v| v.cve_after_year?(min_year) }

        files_written = gh_advisories.filter_map(&:sync).flatten.compact
        puts "\nSync completed"
        if files_written.empty?
          puts "Nothing to sync today! All CVEs starting from #{min_year} are already present"
        else
          puts "Wrote these files:\n#{files_written.to_yaml}"
        end
        files_written
      end
    end
  end

  class GraphQLAPIClient
    GITHUB_API_URL = "https://api.github.com/graphql".freeze
    GitHubApiTokenMissingError = Class.new(StandardError)

    # return a lazy initialized connection to github api
    def github_api(adapter = :net_http)
      @github_api ||= begin
        puts "Initializing GitHub API connection to URL: #{GITHUB_API_URL}"
        Faraday.new do |conn_builder|
          conn_builder.adapter adapter
          conn_builder.headers = {
            "User-Agent" => "rubysec/ruby-advisory-db rubysec sync script",
            "Content-Type" => "application/json",
            "Authorization" => "token #{github_api_token}"
          }
        end
      end
    end

    # An error class which gets raised when a GraphQL request fails
    GitHubGraphQLAPIError = Class.new(StandardError)

    # all interactions with the API go through this method to standardize
    # error checking and how queries and requests are formed
    def github_graphql_query(graphql_query_name, graphql_variables = {})
      graphql_query_str = GraphQLQueries.const_get graphql_query_name
      graphql_body = JSON.generate(query: graphql_query_str, variables: graphql_variables)
      puts "Executing GraphQL request: #{graphql_query_name}. Request variables:\n#{graphql_variables.to_yaml}\n"
      faraday_response = github_api.post do |req|
        req.url GITHUB_API_URL
        req.body = graphql_body
      end
      puts "Got response code: #{faraday_response.status}"
      if faraday_response.status != 200
        raise(
          GitHubGraphQLAPIError,
          "GitHub GraphQL request to #{faraday_response.env.url} failed: #{faraday_response.body}"
        )
      end
      body_obj = JSON.parse faraday_response.body
      if body_obj["errors"]
        raise(GitHubGraphQLAPIError, body_obj["errors"].map { |e| e["message"] }.join(", "))
      end
      body_obj
    end

    # Retrieve a security advisory by GHSA ID, including every
    #    page of vulnerabilities.
    # This bypasses the bulk securityVulnerabilities discovery query.
    def advisories_from_urls(urls)
      puts "TBD: WORK TO BE"
      puts urls.inspect
    end

    def all_rubygem_advisories(gem_name: nil)
      advisories = {}
      retrieve_all_rubygem_vulnerabilities(gem_name: gem_name).each do |vulnerability|
        advisory = GitHubAdvisory.new(vulnerability["advisory"])
        next if advisory.withdrawn?
        advisories[advisory.primary_id] ||= advisory
        advisories[advisory.primary_id].vulnerabilities << vulnerability.except("advisory")
      end
      advisories.values
    end

    def retrieve_all_rubygem_vulnerabilities(max_pages = 1000, page_size = 100, gem_name: nil)
      all_vulnerabilities = []
      variables = { "first" => page_size, "gem_name" => gem_name }
      max_pages.times do |page_num|
        puts "Getting page #{page_num + 1} of GitHub Vulnerabilities"
        page = github_graphql_query(:RUBYGEM_VULNERABILITIES_WITH_GITHUB_ADVISORIES, variables)
        vulnerabilities_this_page = page["data"]["securityVulnerabilities"]["nodes"]
        all_vulnerabilities += vulnerabilities_this_page
        break unless page["data"]["securityVulnerabilities"]["pageInfo"]["hasNextPage"] == true
        variables["after"] = page["data"]["securityVulnerabilities"]["pageInfo"]["endCursor"]
      end
      puts "Retrieved #{all_vulnerabilities.length} Vulnerabilities from GitHub API"
      all_vulnerabilities
    end

    module GraphQLQueries
      RUBYGEM_VULNERABILITIES_WITH_GITHUB_ADVISORIES = <<-GRAPHQL.freeze
        query($first: Int, $after: String, $gem_name: String) {
          securityVulnerabilities(first: $first, after: $after, ecosystem:RUBYGEMS, package: $gem_name) {
            pageInfo {
              endCursor
              hasNextPage
              hasPreviousPage
              startCursor
            }
            nodes {
              package {
                name
                ecosystem
              }
              vulnerableVersionRange
              firstPatchedVersion {
                identifier
              }
              advisory {
                identifiers {
                  type
                  value
                }
                summary
                description
                severity
                cvssSeverities {
                  cvssV3 {
                    score
                    vectorString
                  }
                  cvssV4 {
                    score
                    vectorString
                  }
                }
                references {
                  url
                }
                publishedAt
                withdrawnAt
              }
            }
          }
        }
      GRAPHQL
    end

    private

    def github_api_token
      unless ENV["GH_API_TOKEN"]
        raise(
          GitHubApiTokenMissingError,
          "Unable to make API requests.  Must define 'GH_API_TOKEN' environment variable."
        )
      end
      ENV["GH_API_TOKEN"]
    end
  end

  class GitHubAdvisory
    class Package
      NORMALISED_NAMES = {
        "arabic-prawn"  => "Arabic-Prawn",
        "redcloth"      => "RedCloth",
      }
      attr_reader :name
      def initialize(advisory, name)
        @advisory = advisory
        @name = name
      end
      def updating?
        File.exist? filename
      end
      def filename
        # These packages appear to have been named differently in the past
        # This 'corrects' them so updates don't affect existing vulnerabilities
        package_name = NORMALISED_NAMES.fetch(name, name)
        primary_filename = File.join("gems", package_name, "#{@advisory.primary_id}.yml")
        return primary_filename if File.exist?(primary_filename)
        return primary_filename unless @advisory.cve_id
        cve_filename = File.join("gems", package_name, "#{@advisory.cve_id}.yml")
        File.exist?(cve_filename) ? cve_filename : primary_filename
      end
      def framework
        case name
        when "actioncable", "actionmailbox", "actionmailer", "actionpack",
             "actiontext", "actionview", "activejob", "activemodel",
             "activerecord", "activestorage", "activesupport", "railties",
             "jquery-rails"
          "rails"
        end
      end
      def to_h
        {
          "gem" => name,
          "framework" => framework,
        }.merge(@advisory.to_h)
      end
      def merge_data(saved_data)
        data = {}
        # Creating the hash like this makes the key insert order consistent so
        # the output should always be the same for the same data
        KEYS.each do |key|
          data[key] = saved_data[key] || to_h[key]
        end
        data.compact!
      end
      KEYS = %w[
        gem library framework platform cve osvdb ghsa url title date description
        cvss_v2 cvss_v3 cvss_v4 unaffected_versions patched_versions related notes
      ].freeze
    end

    attr_reader :advisory, :vulnerabilities
    def initialize(advisory)
      @advisory = advisory
      @vulnerabilities = []
    end
    def self.formatted_yaml(data)
      yaml = data.to_yaml
      formatted_yaml = indent_mapping_sequences(yaml)
      return formatted_yaml if yaml_round_trips?(formatted_yaml, data)
      yaml
    end
    def self.indent_mapping_sequences(yaml)
      active_sequence_indents = []
      pending_sequence_indent = nil
      block_scalar_indent = nil
      yaml.lines.map do |line|
        if line.strip.empty? || line.start_with?("---")
          next line
        end
        indent = line[/\A */].length
        if block_scalar_indent
          if indent > block_scalar_indent
            next "#{'  ' * active_sequence_indents.length}#{line}"
          end
          block_scalar_indent = nil
        end
        sequence_item = line.match?(/\A\s*-\s/)
        active_sequence_indents.pop while active_sequence_indents.any? &&
          indent <= active_sequence_indents.last &&
          !(sequence_item && indent == active_sequence_indents.last)
        if sequence_item && pending_sequence_indent == indent
          active_sequence_indents << indent
        end
        pending_sequence_indent = sequence_indent_after_mapping_key(line, indent)
        block_scalar_indent = indent if block_scalar_header?(line)
        "#{'  ' * active_sequence_indents.length}#{line}"
      end.join
    end
    def self.sequence_indent_after_mapping_key(line, indent)
      if line.match?(/\A\s*-\s+.*:\s*\z/)
        indent + 2
      elsif line.match?(/\A\s*[^#].*:\s*\z/)
        indent
      end
    end
    def self.block_scalar_header?(line)
      line.match?(/\A\s*(?:-\s+)?[^#]+:\s*[>|](?:[+-]?[1-9]?|[1-9][+-])\s*\z/)
    end
    def self.yaml_round_trips?(yaml, data)
      YAML.safe_load(yaml, permitted_classes: [Date]) == data
    rescue Psych::Exception
      false
    end
    private_class_method :indent_mapping_sequences, :sequence_indent_after_mapping_key,
                         :block_scalar_header?, :yaml_round_trips?

    def identifier_list
      advisory["identifiers"]
    end
    # extract the CVE identifier from the GitHub Advisory identifier list
    def cve_id
      cve_id_obj = identifier_list.find { |id| id["type"] == "CVE" }
      return nil unless cve_id_obj
      cve_id_obj["value"]
    end
    def ghsa_id
      id_obj = identifier_list.find { |id| id["type"] == "GHSA" }
      return nil unless id_obj
      id_obj["value"]
    end
    # advisories should be identified by GHSA ID; fall back to the CVE ID
    # for records without a GitHub Security Advisory ID
    def primary_id
      return ghsa_id if ghsa_id
      cve_id
    end
    # return a date as a string like 2019-03-21.
    def published_day
      return unless advisory["publishedAt"]
      pub_date = Date.parse(advisory["publishedAt"])
      # pub_date.strftime("%Y-%m-%d")
      pub_date
    end
    def withdrawn?
      !advisory["withdrawnAt"].nil?
    end
    def cvss_v3
      cvss_score("cvssV3")
    end
    def cvss_v4
      cvss_score("cvssV4")
    end
    def cvss_score(version)
      severity = advisory.dig("cvssSeverities", version)
      return if severity.nil? || severity["vectorString"].nil?
      severity["score"].to_f
    end
    def external_reference
      ref_obj = advisory["references"].find do |ref|
        !ref["url"].start_with?("https://nvd.nist.gov/vuln/detail/")
      end
      ref_obj["url"]
    end
    def packages
      vulnerabilities.map { |v| v["package"]["name"] }.uniq.map do |name|
        Package.new(self, name)
      end
    end
    def to_h
      {
        "cve"         => (cve_id[4..20] if cve_id),
        "date"        => published_day,
        "ghsa"        => ghsa_id[5..],
        "url"         => external_reference,
        "title"       => advisory["summary"],
        "description" => advisory["description"],
        "cvss_v3"     => cvss_v3,
        "cvss_v4"     => cvss_v4,
      }.compact
    end
    def sync
      packages.map do |package|
        if package.updating?
          update(package)
        else
          create(package)
        end
      end
    end
    def update(package)
      saved_data = YAML.safe_load_file(package.filename, permitted_classes: [Date])
      new_data = package.merge_data(saved_data)
      patched = patched_versions_for(package)
      if patched.any? && (new_data["patched_versions"].nil? || new_data["patched_versions"].empty?)
        new_data["patched_versions"] = patched
      end
      return if saved_data == new_data
      File.open(package.filename, 'w') do |file|
        file.write self.class.formatted_yaml(new_data)
      end
      puts "Updated: #{package.filename}"
      package.filename
    end
    def vulnerable_version_ranges_for(package)
      vulnerabilities.select { |v|
        v['package']['name'] == package.name
      }.map { |v|
        v['vulnerableVersionRange'].split(', ',2).map do |version_range|
          version_range.split(' ',2)
        end
      }.sort_by { |version_range| range_order(version_range) }
    end
    # A range with no lower bound ("< 1.2.3"), or with a start RubyGems cannot parse, sorts first.
    # At the same start, ">" sorts after ">=" and "=", which cover the start itself.
    def range_order(version_range)
      operator, version = version_range.first
      starts = %w[>= > =].include?(operator) && Gem::Version.correct?(version)
      starts ? [1, Gem::Version.new(version), operator == '>' ? 1 : 0] : [0]
    end
    def unaffected_versions_for(package)
      if (version_range = vulnerable_version_ranges_for(package).first)
        lower_version_range = version_range[0]
        operator, version   = lower_version_range
        return unless Gem::Version.correct?(version.to_s)
        case operator
        when '>'
          ["<= #{version}"]
        when '>=', '='
          ["< #{version}"]
        end
      end
    end
    def first_patched_versions_for(package)
      versions = vulnerabilities.filter_map { |v|
        v.dig('firstPatchedVersion', 'identifier') if v['package']['name'] == package.name
      }
      return versions.sort unless versions.all? { |version| Gem::Version.correct?(version) }
      versions.sort_by { |version| Gem::Version.new(version) }
    end
    def patched_versions_for(package)
      *older, newest = first_patched_versions_for(package)
      return [] unless newest
      ranges    = vulnerable_version_ranges_for(package)
      versions  = older + [newest] + ranges.flatten(1).map(&:last)
      parseable = versions.all? { |version| Gem::Version.correct?(version) }
      older.map { |patched|
        parseable ? patched_until_next_range(patched, ranges) : "~> #{patched}"
      } << ">= #{newest}"
    end
    # "~> 3.33.1" stops at 3.34, so it flags 3.34.0 when GitHub's next vulnerable range only starts
    # at 4.0, and it covers 2.2.11 when a range starts there. The lowest start above the fix decides.
    def patched_until_next_range(patched, ranges)
      fix = Gem::Version.new(patched)
      later, earlier = ranges.partition { |version_range| starts_after?(version_range, fix) }
      return "~> #{patched}" unless later.any? && earlier.all? { |version_range| ends_by?(version_range, fix) }
      operator, start = later.first.first
      next_start = Gem::Version.new(start)
      if next_start.release < fix.bump
        ">= #{patched}, #{operator == '>' ? '<=' : '<'} #{start}"
      elsif (minor_line = minor_line_ending_at(next_start, patched))
        "~> #{minor_line}, >= #{patched}"
      else
        "~> #{patched}"
      end
    end
    def starts_after?(version_range, version)
      operator, start = version_range.first
      %w[>= > =].include?(operator) && Gem::Version.new(start) > version
    end
    def ends_by?(version_range, version)
      operator, upper = version_range.last
      case operator
      when '<'       then Gem::Version.new(upper) <= version
      when '<=', '=' then Gem::Version.new(upper) < version
      end
    end
    # "3.33" for a fix in 3.33.1 when the next range starts at 4.0. A fourth segment is a backport,
    # which a later X.Y.Z can predate: cgi 0.1.1 came out a year before the fix in 0.1.0.2.
    def minor_line_ending_at(next_start, patched)
      major, minor, *rest = patched.split('.')
      return unless rest.size == 1 && !Gem::Version.new(patched).prerelease?
      minor_line = "#{major}.#{minor}"
      minor_line if Gem::Version.new(minor_line).bump == next_start.release
    end
    def create(package)
      filename_to_write = package.filename
      new_data = package.merge_data(
        # Include each score only if we have one, else no field.
        {
          "cvss_v3" => cvss_v3,
          "cvss_v4" => cvss_v4,
        }.compact
      )
      if (unaffected_versions = unaffected_versions_for(package))
        new_data['unaffected_versions'] = unaffected_versions
      end
      patched_versions = patched_versions_for(package)
      if !patched_versions.empty?
        new_data['patched_versions'] = patched_versions
      else
        new_data['notes'] = "Never patched"
      end
      # populate the related information
      new_data["related"] = {
        "url" => advisory["references"].map { |reference| reference['url'] }.reject(&:empty?)
      }
      FileUtils.mkdir_p(File.dirname(filename_to_write))
      File.open(filename_to_write, "w") do |file|
        # create an automatically generated advisory yaml file
        file.write self.class.formatted_yaml(new_data)
      end
      puts "Wrote: #{filename_to_write}"
      filename_to_write
    end
    def cve_after_year?(year)
      # all advisories without a CVE are included too
      return true unless cve_id
      _, cve_year = cve_id.match(/^CVE-(\d+)-\d+$/).to_a
      cve_year.to_i >= year
    end
  end
end

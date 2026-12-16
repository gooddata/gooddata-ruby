module Support
  module CleanupHelper
    STALE_PROJECT_TITLE_PREFIXES = [
      'LCM spec master project (',
      'LCM SPEC PROJECT ',
      'LCM spec Client With Conflicting LDM Changes',
      'Insurance Demo Workspace NEW ',
      'LCM spec Development Project',
      'Output Stage Project '
    ].freeze
    STALE_PROJECT_MIN_AGE = 24 * 60 * 60
    STALE_PROJECTS_PER_RUN = 200

    class << self
      def delete_projects(projects)
        projects.compact.uniq(&:pid).each { |project| delete_project(project) }
      end

      def delete_project(project)
        project.reload!
        return if project.deleted?

        begin
          # We need to delete the output stage explicitly
          # because of https://jira.intgdc.com/browse/DSS-2967
          project.add && project.add.output_stage && project.add.output_stage.delete
        rescue StandardError => e
          GoodData.logger.warn("Failed to delete output stage of project #{project.pid}. #{e}")
        end

        GoodData.logger.info("Deleting project \"#{project.title}\" with ID #{project.pid}")
        project.delete
      rescue StandardError => e
        GoodData.logger.warn("Failed to delete project #{project.pid}. #{e}")
        GoodData.logger.warn("Backtrace:\n#{e.backtrace.join("\n")}")
      end

      # Deletes enabled suite projects older than STALE_PROJECT_MIN_AGE that an
      # earlier run left behind, at most STALE_PROJECTS_PER_RUN per call.
      # keep_pids protects projects that this run uses on purpose, for example
      # the development project of a REUSE_PROJECT run.
      def delete_stale_projects(client, keep_pids: [], now: Time.now)
        started = Time.now
        stale = client.projects(:all).select { |project| stale?(project, now, keep_pids) }
        GoodData.logger.info("Found #{stale.size} stale LCM spec projects, deleting up to #{STALE_PROJECTS_PER_RUN}")
        delete_projects(stale.first(STALE_PROJECTS_PER_RUN))
        GoodData.logger.info("Stale LCM spec project sweep took #{(Time.now - started).round} s")
      rescue StandardError => e
        GoodData.logger.warn("Failed to delete stale LCM spec projects. #{e}")
      end

      def stale?(project, now, keep_pids = [])
        project.state == :enabled &&
          !keep_pids.include?(project.pid) &&
          STALE_PROJECT_TITLE_PREFIXES.any? { |prefix| project.title.start_with?(prefix) } &&
          project.created < now - STALE_PROJECT_MIN_AGE
      end
    end
  end
end

module Career
  module JobApplications
    class UpdateStatusService
      Result = Struct.new(:success?, :job_application, :errors)

      def self.call(job_application:, actor:, params:, comment: nil)
        job_application.update_status!(params.except(:company_name), actor: actor, comment: comment)
        Result.new(true, job_application, [])
      rescue ActiveRecord::RecordInvalid => e
        errors = e.record == job_application ? job_application.errors.full_messages : [ e.message ]
        Result.new(false, job_application, errors)
      end
    end
  end
end

module Career
  class ProfilesController < ApplicationController
    before_action :set_profile

    def show
    end

    def edit
    end

    def update
      if @profile.update(profile_params)
        redirect_to career_profile_path, notice: "Career profile updated"
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def set_profile
      @profile = Current.account.career_profile || Current.account.build_career_profile
      @profile.links.load if @profile.persisted?
      @profile.carl_stories.load if @profile.persisted?
    end

    def profile_params
      fields = Career::Profile::CONTACT_FIELDS - [ "applicant_name" ]
      fields += Career::Profile::PROFILE_FIELDS
      fields += [ "applicant_name", *Career::Profile::SALARY_FIELDS ] if @profile_owner
      attributes = params.require(:career_profile).permit(*fields)
      return attributes unless @profile_owner && params[:experience].is_a?(ActionController::Parameters)

      attributes.merge(experience: experience_params)
    end
  end
end

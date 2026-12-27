module Settings
  module Career
    class McpAccessTokensController < ApplicationController
      before_action :set_account_membership

      def index
        load_page
      end

      def create
        @issued_token = ::Career::McpAccessToken.issue!(
          account_membership: @account_membership,
          name: credential_params[:name],
          scopes: credential_params[:scopes],
          audience: OpenGrowthMcp::Configuration.resource
        )
        @plaintext_token = @issued_token.plaintext_token
        response.headers["Cache-Control"] = "no-store, private"
        load_page
        render :index, status: :created
      rescue ActiveRecord::RecordInvalid => error
        load_page(credential: error.record)
        render :index, status: :unprocessable_entity
      end

      def destroy
        @account_membership.career_mcp_access_tokens.find(params[:id]).revoke!
        redirect_to settings_career_mcp_access_tokens_path, notice: t("settings.mcp_access.revoked")
      end

      private

      def set_account_membership
        @account_membership = Current.user.account_memberships.find_by!(account: Current.account)
      end

      def load_page(credential: nil)
        @section = "mcp_access"
        @endpoint = OpenGrowthMcp::Configuration.resource
        @credentials = @account_membership.career_mcp_access_tokens.newest_first
        @credential = credential || @account_membership.career_mcp_access_tokens.build
      end

      def credential_params
        params.require(:career_mcp_access_token).permit(:name, scopes: [])
      end
    end
  end
end

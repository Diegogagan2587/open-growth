module OpenGrowthMcp::Configuration
  def self.origin
    ENV.fetch("OPEN_BUDGET_MCP_ORIGIN") do
      Rails.env.development? ? "http://localhost:#{ENV.fetch('PORT', 3000)}" : "https://dashboard.dvloper-z.com"
    end
  end
end

# frozen_string_literal: true

#-- copyright
# OpenProject is an open source project management software.
# Copyright (C) the OpenProject GmbH
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License version 3.
#
# OpenProject is a fork of ChiliProject, which is a fork of Redmine. The copyright follows:
# Copyright (C) 2006-2013 Jean-Philippe Lang
# Copyright (C) 2010-2013 the ChiliProject Team
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program. If not, see <https://www.gnu.org/licenses/>.
#
# See COPYRIGHT and LICENSE files for more details.
#++

require "spec_helper"

RSpec.describe "Portfolio management unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[portfolio_management] } do
  shared_let(:admin) { create(:admin) }
  shared_let(:creator_role) { create(:project_creator_role) }
  shared_let(:portfolio_creator) { create(:user, global_permissions: %i[add_portfolios add_programs]) }
  shared_let(:portfolio) { create(:portfolio, name: "Existing portfolio") }

  before do
    allow(Setting).to receive(:new_project_user_role_id).and_return(creator_role.id.to_s)
  end

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "lists portfolios without an upsell banner", :aggregate_failures do
    login_as(admin)

    get portfolios_path

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
    expect(response.body).to include("Existing portfolio")
  end

  it "shows the portfolio creation wizard without an upsell banner", :aggregate_failures do
    login_as(portfolio_creator)

    get new_portfolio_path

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
    expect(response.body).to include("Continue")
  end

  it "lets a user with the global permissions create a portfolio and a program", :aggregate_failures do
    login_as(portfolio_creator)

    post portfolios_path, params: { project: { name: "Unlocked portfolio", workspace_type: "portfolio" } }
    expect(Project.find_by(name: "Unlocked portfolio")&.workspace_type).to eq("portfolio")

    post programs_path, params: { project: { name: "Unlocked program", workspace_type: "program" } }
    expect(Project.find_by(name: "Unlocked program")&.workspace_type).to eq("program")
  end

  it "offers the portfolio filter on the project list" do
    login_as(admin)
    filter = Queries::Projects::Filters::PortfolioFilter.create!(name: :portfolio, operator: "=", values: [])

    expect(filter).to be_available
  end

  it "shows the portfolios menu entry without an upsell" do
    item = Redmine::MenuManager.items(:global_menu).find { it.name == :portfolios }

    expect(item.enterprise_feature_missing?).to be(false)
  end

  it "lists the unlock in the frontend configuration" do
    login_as(admin)

    get "/api/v3/configuration"

    expect(response.body).to include_json("portfolio_management".to_json).at_path("availableFeatures")
  end
end

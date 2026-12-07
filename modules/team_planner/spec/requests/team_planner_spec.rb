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

RSpec.describe "Team planners", :skip_csrf, type: :rails_request do
  let(:project_a) { create(:project) }
  let(:project_b) { create(:project) }
  let(:user) do
    create(:user,
           member_with_permissions: {
             project_a => %i[view_work_packages view_team_planner manage_team_planner select_project_modules],
             project_b => %i[view_work_packages view_team_planner]
           })
  end
  let(:query) { create(:query, project: project_a, user:) }
  let(:other_user) { create(:user) }
  let!(:other_project_query) { create(:query, project: project_b, user: other_user, public: true) }

  before do
    create(:view_team_planner, query:)
    create(:view_team_planner, query: other_project_query)
    login_as(user)
  end

  describe "DELETE /projects/:project_id/team_planners/:id", with_ee: %i[team_planner_view] do
    it "redirects with 303 See Other" do
      delete project_team_planner_path(project_a, query)
      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(project_team_planners_path(project_a))
    end

    it "does not delete team planners from another project" do
      delete project_team_planner_path(project_a, other_project_query)

      expect(response).to have_http_status(:not_found)
      expect(Query.exists?(other_project_query.id)).to be(true)
    end
  end

  context "when unlocked without a token", with_config: { unlocked_features: %w[team_planner_view] } do
    it "shows the project planner list and its creation button" do
      get project_team_planners_path(project_a)

      expect(response).to have_http_status(:ok)
      expect(response.body).to have_css("#add-team-planner-button")
      expect(response.body).to have_link(query.name, href: project_team_planner_path(project_a, query))
      expect(response.body).to have_css('[data-name="team_planner_view"]')
      expect(response.body).to have_no_css('[data-name="team_planner_view"] .upsell-colored')
    end

    it "allows enabling the project module from settings" do
      project_a.enabled_module_names = %w[work_package_tracking]
      settings_path = project_settings_modules_path(project_a)

      get settings_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to have_unchecked_field("project_enabled_module_names_team_planner_view")
      expect(response.body).to have_no_css('label[for="project_enabled_module_names_team_planner_view"] .upsell-colored')

      patch settings_path, params: { project: { enabled_module_names: %w[work_package_tracking team_planner_view] } }

      expect(response).to redirect_to(settings_path)
      expect(project_a.reload).to be_module_enabled(:team_planner_view)
    end

    it "renders the planner for a user with view permission" do
      get project_team_planner_path(project_b, other_project_query)

      expect(response).to have_http_status(:ok)
      expect(response.body).to have_css("opce-team-planner-view")
    end

    it "lists the unlock in the frontend configuration" do
      get "/api/v3/configuration"

      expect(response).to have_http_status(:ok)
      expect(response.body).to be_json_eql(%w[team_planner_view].to_json).at_path("availableFeatures")
    end
  end
end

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

RSpec.describe "Resource management unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[resource_management] } do
  shared_let(:project) { create(:project, enabled_module_names: %w[work_package_tracking resource_management]) }
  shared_let(:user) do
    create(:user,
           member_with_permissions: {
             project => %i[view_work_packages view_resource_planners manage_public_resource_planners
                           allocate_user_resources select_project_modules]
           },
           global_permissions: %i[view_global_resource_planners])
  end
  shared_let(:outsider) do
    create(:user, member_with_permissions: { project => %i[view_work_packages] })
  end
  shared_let(:work_package) { create(:work_package, project:) }

  let(:turbo_headers) { { "Accept" => "text/vnd.turbo-stream.html" } }

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "renders project planners without a banner" do
    login_as(user)

    get project_resource_planners_path(project)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
  end

  it "opens the new planner dialog instead of answering 403" do
    login_as(user)

    get new_project_resource_planner_path(project), headers: turbo_headers

    expect(response).to have_http_status(:ok)
  end

  it "still forbids users without the permission" do
    login_as(outsider)

    get project_resource_planners_path(project)

    expect(response).to have_http_status(:forbidden)
  end

  it "lists global planners without a banner" do
    login_as(user)

    get resource_planners_path

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
  end

  it "lets the module be enabled without an upsell icon" do
    login_as(user)

    get project_settings_modules_path(project)

    expect(response).to have_http_status(:ok)
    label = Capybara.string(response.body).find('label[for="project_enabled_module_names_resource_management"]')
    expect(label).to have_no_css(".upsell-colored")
  end

  it "exposes allocation data on the work package API", :aggregate_failures do
    login_as(user)

    get "/api/v3/work_packages/#{work_package.id}"

    expect(response).to have_http_status(:ok)
    expect(response.body).to have_json_path("allocatedTime")
    expect(response.body).to have_json_path("_links/allocateResource")
  end

  it "lists the unlock in the frontend configuration" do
    login_as(user)

    get "/api/v3/configuration"

    expect(response.body).to include_json("resource_management".to_json).at_path("availableFeatures")
  end

  describe "creating a placeholder user from a planner" do
    shared_let(:placeholder_manager) do
      create(:user, global_permissions: %i[manage_placeholder_user])
    end

    let(:criteria) { [{ name: { operator: "~", values: ["dev"] } }].to_json }

    subject(:perform) do
      post resource_management_placeholder_users_path,
           params: { placeholder_user: { name: "Planner placeholder" }, filters: criteria },
           as: :turbo_stream
    end

    before { login_as(placeholder_manager) }

    it "is rejected while only resource_management is unlocked" do
      expect { perform }.not_to change(PlaceholderUser, :count)
      expect(response).to have_http_status(:unprocessable_entity)
    end

    context "with placeholder users unlocked too",
            with_config: { unlocked_features: %w[resource_management placeholder_users] } do
      it "creates the placeholder user" do
        expect { perform }.to change(PlaceholderUser, :count).by(1)
        expect(PlaceholderUser.find_by(name: "Planner placeholder")).to be_present
      end
    end
  end
end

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

RSpec.describe "Automations unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[custom_actions] } do
  shared_let(:admin) { create(:admin) }
  shared_let(:project) { create(:project) }
  shared_let(:work_package) { create(:work_package, project:) }
  shared_let(:editor) do
    create(:user, member_with_permissions: { project => %i[view_work_packages edit_work_packages] })
  end

  let!(:automation) { create(:automation, :with_button_trigger, actions: [Automations::Actions::AssignedTo.new]) }

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "shows the index with an enabled create button and no banner", :aggregate_failures do
    login_as(admin)

    get automations_path

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
    page = Capybara.string(response.body)
    expect(page).to have_link(href: new_automation_path)
    expect(page).to have_no_css("[data-test-selector='op-admin-automations--button-new'][aria-disabled='true']")
  end

  it "renders new and edit instead of redirecting", :aggregate_failures do
    login_as(admin)

    get new_automation_path
    expect(response).to have_http_status(:ok)

    get edit_automation_path(automation)
    expect(response).to have_http_status(:ok)
  end

  it "creates an automation with a button trigger" do
    login_as(admin)

    post automations_path,
         params: {
           automation: {
             name: "Assign to admin",
             triggers_attributes: { "0" => { type: "Automations::Triggers::Button", options: { button_label: "Assign" } } },
             actions: { assigned_to: admin.id }
           }
         }

    expect(Automation.find_by(name: "Assign to admin")).to be_present
  end

  it "updates an automation" do
    login_as(admin)

    patch automation_path(automation),
          params: { automation: { name: "Renamed", actions: { assigned_to: admin.id } } }

    expect(automation.reload.name).to eq("Renamed")
  end

  it "lists the automation as a custom action link on the work package" do
    login_as(editor)

    get "/api/v3/work_packages/#{work_package.id}"

    expect(response).to have_http_status(:ok)
    expect(response.body).to be_json_eql("/api/v3/custom_actions/#{automation.id}".to_json)
                               .at_path("_links/customActions/0/href")
  end

  it "lists the unlock in the frontend configuration" do
    login_as(admin)

    get "/api/v3/configuration"

    expect(response.body).to include_json("custom_actions".to_json).at_path("availableFeatures")
  end

  context "as a non-admin" do
    it "is forbidden" do
      login_as(editor)

      get new_automation_path

      expect(response).to have_http_status(:forbidden)
    end
  end
end

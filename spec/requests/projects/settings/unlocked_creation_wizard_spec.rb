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

RSpec.describe "Project initiation request unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[project_creation_wizard] } do
  shared_let(:admin) { create(:admin) }
  shared_let(:type) { create(:type_with_workflow) }

  let(:project) { create(:project, types: [type], project_creation_wizard_enabled: false) }

  before { login_as(admin) }

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "shows the settings page without a banner" do
    get project_settings_creation_wizard_path(project)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
  end

  it "enables and disables the wizard", :aggregate_failures do
    post toggle_project_settings_creation_wizard_path(project)

    expect(response).to have_http_status(:see_other)
    expect(flash[:error]).to be_nil
    expect(project.reload.project_creation_wizard_enabled).to be(true)

    post toggle_project_settings_creation_wizard_path(project)

    expect(project.reload.project_creation_wizard_enabled).to be(false)
  end

  it "still enforces the activation conditions", :aggregate_failures do
    bare = create(:project, no_types: true, project_creation_wizard_enabled: false)

    post toggle_project_settings_creation_wizard_path(bare)

    expect(flash[:error]).to eq(I18n.t("projects.settings.creation_wizard.errors.no_work_package_type"))
    expect(bare.reload.project_creation_wizard_enabled).to be(false)
  end

  it "opens the wizard once it is enabled", :aggregate_failures do
    project.update!(project_creation_wizard_enabled: true)
    create(:project_custom_field_project_mapping, project:, creation_wizard: true)

    get project_creation_wizard_path(project)

    expect(response).to have_http_status(:ok)
    expect(flash[:error]).to be_nil
  end

  it "lists the unlock in the frontend configuration" do
    get "/api/v3/configuration"

    expect(response.body).to include_json("project_creation_wizard".to_json).at_path("availableFeatures")
  end
end

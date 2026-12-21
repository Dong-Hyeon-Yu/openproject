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

RSpec.describe "Custom field hierarchies unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[custom_field_hierarchies] } do
  shared_let(:admin) { create(:admin) }

  current_user { admin }

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "shows the work package custom field list without a banner" do
    get admin_settings_work_package_custom_fields_path

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
  end

  it "creates a hierarchy work package custom field", :aggregate_failures do
    post admin_settings_work_package_custom_fields_path,
         params: { type: "WorkPackageCustomField", custom_field: { name: "Department", field_format: "hierarchy" } }

    expect(response).to have_http_status(:redirect)
    expect(CustomField.find_by!(name: "Department").field_format).to eq("hierarchy")
  end

  it "shows the details page of an existing hierarchy field without a banner" do
    custom_field = create(:wp_custom_field, :hierarchy)

    get edit_admin_settings_work_package_custom_field_path(custom_field)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner-custom-field-hierarchies")
  end

  it "adds an item to a hierarchy field" do
    custom_field = create(:wp_custom_field, :hierarchy)
    root = custom_field.hierarchy_root

    post custom_field_items_path(custom_field), params: { parent_id: root.id, label: "Sales", short: "S" }

    expect(root.reload.children.map(&:label)).to include("Sales")
  end

  it "offers the hierarchy format without an upsell" do
    expect(OpenProject::CustomFieldFormat.find_by(name: "hierarchy").enterprise_feature_allowed?).to be(true)
  end

  it "lists the unlock in the frontend configuration" do
    get "/api/v3/configuration"

    expect(response.body).to include_json("custom_field_hierarchies".to_json).at_path("availableFeatures")
  end

  context "as a non-admin" do
    current_user { create(:user) }

    it "is forbidden" do
      get admin_settings_work_package_custom_fields_path

      expect(response).to have_http_status(:forbidden)
    end
  end
end

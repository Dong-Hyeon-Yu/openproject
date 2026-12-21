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

RSpec.describe "Work package subject generation unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[work_package_subject_generation] } do
  include API::V3::Utilities::PathHelper

  shared_let(:admin) { create(:admin) }
  shared_let(:status) { create(:default_status, name: "Inhouse open") }
  shared_let(:priority) { create(:default_priority) }
  shared_let(:wp_type) { create(:type) }
  shared_let(:project) { create(:project, types: [wp_type]) }

  let(:generated_params) do
    { work_package_types_forms_defaults_form_model: { subject_configuration: "generated",
                                                      pattern: "Status: {{status}}" } }
  end

  before { login_as(admin) }

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "renders the defaults tab with enabled generation and no banner", :aggregate_failures do
    get edit_type_defaults_path(wp_type)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
    page = Capybara.string(response.body)
    expect(page).to have_css("input[type=radio][value=generated]:not([disabled])")
  end

  it "saves a generated subject pattern" do
    put type_defaults_path(wp_type), params: generated_params

    expect(response).to redirect_to(edit_type_defaults_path(wp_type))
    expect(wp_type.reload.default_variant.patterns.subject)
      .to have_attributes(blueprint: "Status: {{status}}", enabled: true)
  end

  it "applies a stored pattern to work packages created through the API" do
    wp_type.default_variant.update!(patterns: { subject: { blueprint: "Status: {{status}}", enabled: true } })

    post api_v3_paths.work_packages_by_project(project.id),
         params: { _links: { type: { href: api_v3_paths.type(wp_type.id) } } }.to_json,
         headers: { "CONTENT_TYPE" => "application/json" }

    expect(response).to have_http_status(:created)
    expect(WorkPackage.order(:id).last.subject).to eq("Status: Inhouse open")
  end

  it "still rejects an unknown token with 422" do
    put type_defaults_path(wp_type),
        params: { work_package_types_forms_defaults_form_model: { subject_configuration: "generated",
                                                                  pattern: "{{no_such_token}}" } }

    expect(response).to have_http_status(:unprocessable_entity)
  end

  context "as a non-admin" do
    it "is forbidden" do
      login_as(create(:user))

      put type_defaults_path(wp_type), params: generated_params

      expect(response).to have_http_status(:forbidden)
    end
  end
end

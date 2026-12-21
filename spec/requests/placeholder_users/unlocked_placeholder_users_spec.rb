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

RSpec.describe "Placeholder users unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[placeholder_users] } do
  shared_let(:admin) { create(:admin) }
  shared_let(:manager) { create(:user, global_permissions: %i[manage_placeholder_user]) }

  let(:json_headers) { { "CONTENT_TYPE" => "application/json" } }

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "lists placeholder users without an upsell banner" do
    login_as(admin)

    get placeholder_users_path

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
    expect(response.body).to include(new_placeholder_user_path)
  end

  it "lets a user with the global permission create a placeholder user through the form" do
    login_as(manager)

    post placeholder_users_path, params: { placeholder_user: { name: "Future hire" } }

    expect(PlaceholderUser.find_by(name: "Future hire")).to be_present
  end

  it "creates a placeholder user through API v3 and rejects a duplicate name", :aggregate_failures do
    login_as(admin)

    post "/api/v3/placeholder_users", params: { name: "API placeholder" }.to_json, headers: json_headers
    expect(response).to have_http_status(:created)

    post "/api/v3/placeholder_users", params: { name: "API placeholder" }.to_json, headers: json_headers
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "offers placeholder users in the invite dialog" do
    expect(Users::Invitation::FormModel.available_principal_types).to eq(%w[User PlaceholderUser Group])
  end

  it "lists the unlock in the frontend configuration" do
    login_as(admin)

    get "/api/v3/configuration"

    expect(response.body).to include_json("placeholder_users".to_json).at_path("availableFeatures")
  end
end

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

RSpec.describe "Work package internal comments unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[internal_comments] } do
  shared_let(:project) { create(:project, public: false, enabled_internal_comments: true) }
  shared_let(:work_package) { create(:work_package, project:) }
  shared_let(:member) do
    role = create(:project_role, permissions: %i[view_work_packages add_work_package_comments])
    create(:user, member_with_roles: { project => role })
  end
  shared_let(:internal_commenter) do
    permissions = %i[view_work_packages add_work_package_comments view_internal_comments add_internal_comments]
    role = create(:project_role, permissions:)
    create(:user, member_with_roles: { project => role })
  end

  let(:activities_path) { "/api/v3/work_packages/#{work_package.id}/activities" }

  it "shows internal comments only to members with the appropriate permission", :aggregate_failures do
    expect(EnterpriseToken).not_to be_active

    login_as(member)
    post activities_path, params: { comment: { raw: "Ordinary project update" } }, as: :json
    expect(response).to have_http_status(:created)

    login_as(internal_commenter)
    post activities_path, params: { comment: { raw: "Internal planning note" }, internal: true }, as: :json
    expect(response).to have_http_status(:created)
    expect(response.body).to be_json_eql(true.to_json).at_path("internal")

    get activities_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Internal planning note")

    login_as(member)
    get activities_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Ordinary project update")
    expect(response.body).not_to include("Internal planning note")
  end

  it "rejects internal comments from members who can only post public comments", :aggregate_failures do
    login_as(member)
    expect do
      post activities_path, params: { comment: { raw: "Unauthorized note" }, internal: true }, as: :json
    end.not_to(change { work_package.journals.count })
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "rejects internal comments when the project has not opted in", :aggregate_failures do
    project.update!(enabled_internal_comments: false)
    login_as(internal_commenter)
    expect do
      post activities_path, params: { comment: { raw: "Disabled note" }, internal: true }, as: :json
    end.not_to(change { work_package.journals.count })
    expect(response).to have_http_status(:unprocessable_entity)
  end
end

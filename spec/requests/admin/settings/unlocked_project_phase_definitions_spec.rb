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

RSpec.describe "Project phase definitions unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[customize_life_cycle] } do
  shared_let(:admin) { create(:admin) }
  shared_let(:color) { create(:color) }

  let!(:definition_a) { create(:project_phase_definition) }
  let!(:definition_b) { create(:project_phase_definition) }

  let(:turbo_headers) { { "Accept" => "text/vnd.turbo-stream.html" } }

  current_user { admin }

  it "does not depend on an Enterprise token" do
    expect(EnterpriseToken).not_to be_active
  end

  it "shows the index without a banner" do
    get admin_settings_project_phase_definitions_path

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("op-enterprise-banner")
    expect(response.body).to include(new_admin_settings_project_phase_definition_path)
  end

  it "opens the new form" do
    get new_admin_settings_project_phase_definition_path

    expect(response).to have_http_status(:ok)
  end

  it "creates a definition" do
    post admin_settings_project_phase_definitions_path,
         params: { project_phase_definition: { name: "Inhouse review", color_id: color.id } }

    expect(response).to have_http_status(:see_other)
    expect(Project::PhaseDefinition.find_by(name: "Inhouse review")).to be_present
  end

  it "rejects a start gate without a name with 422" do
    post admin_settings_project_phase_definitions_path,
         params: { project_phase_definition: { name: "Gated", color_id: color.id,
                                               start_gate: "1", start_gate_name: "" } }

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it "updates, moves and deletes a definition", :aggregate_failures do
    patch admin_settings_project_phase_definition_path(definition_a),
          params: { project_phase_definition: { name: "Renamed" } }
    expect(definition_a.reload.name).to eq("Renamed")

    put move_admin_settings_project_phase_definition_path(definition_a),
        params: { list_type: "project_phase_definition", list_id: "", prev_id: definition_b.id.to_s },
        headers: turbo_headers
    expect(response).to have_http_status(:ok)

    delete admin_settings_project_phase_definition_path(definition_b), headers: turbo_headers
    expect(Project::PhaseDefinition.exists?(definition_b.id)).to be(false)
  end

  context "as a non-admin" do
    current_user { create(:user) }

    it "is forbidden" do
      get new_admin_settings_project_phase_definition_path

      expect(response).to have_http_status(:forbidden)
    end
  end
end

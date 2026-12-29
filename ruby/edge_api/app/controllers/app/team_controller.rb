# frozen_string_literal: true

module App
  # GET /app/organisations/:organisation_id/team
  class TeamController < BaseController
    def show
      team = accounts.get_team(actor, deadline:)
      render json: { members: team.members.map { TeamPresenter.member(it) },
                     invites: team.invites.map { TeamPresenter.invite(it) } }
    end
  end
end

# ---------------------------------------------------------------------------
# MeridianGovernance: the five Cedar policies from agentcore.template.json
# (policyEngines[0].policies), attached to the policy engine created in
# gateway.tf. Each statement names the gateway's ARN, so these are created
# after the gateway.
#
# Default deny: nothing below permits an action, the call is denied.
# ---------------------------------------------------------------------------

locals {
  gateway_arn = "arn:${local.partition}:bedrock-agentcore:${var.aws_region}:${local.account}:gateway/${aws_bedrockagentcore_gateway.main.gateway_id}"
}

resource "aws_bedrockagentcore_policy" "read_tools" {
  name             = "meridian_read_tools"
  policy_engine_id = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
  validation_mode  = "FAIL_ON_ANY_FINDINGS"
  description      = "Any authenticated caller may search packages, read package details and read a loyalty balance. In jwt mode the traveler binding below limits the loyalty read to the caller's own traveler."

  definition {
    cedar {
      statement = <<-EOT
        permit(principal, action in [
          AgentCore::Action::"MeridianCatalog___search_trips",
          AgentCore::Action::"MeridianCatalog___compare_packages",
          AgentCore::Action::"MeridianCatalog___price_range",
          AgentCore::Action::"MeridianCatalog___region_inventory",
          AgentCore::Action::"MeridianCatalog___currency_convert",
          AgentCore::Action::"MeridianCatalog___hybrid_trip_search",
          AgentCore::Action::"MeridianHolds___get_package_details",
          AgentCore::Action::"MeridianHolds___loyalty_balance"
        ], resource == AgentCore::Gateway::"${local.gateway_arn}");
      EOT
    }
  }
}

resource "aws_bedrockagentcore_policy" "hold_governance" {
  name             = "meridian_hold_governance"
  policy_engine_id = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
  validation_mode  = "FAIL_ON_ANY_FINDINGS"
  description      = "A courtesy hold runs only after the traveler confirmed it, for at most 12 hours, at most 6 travelers, and within the traveler's saved budget ceiling."

  definition {
    cedar {
      statement = <<-EOT
        permit(principal, action == AgentCore::Action::"MeridianHolds___create_courtesy_hold", resource == AgentCore::Gateway::"${local.gateway_arn}") when {
          context.input.travelerConfirmed == true &&
          context.input.holdMinutes <= 720 &&
          context.input.travelers <= 6 &&
          context.input.totalCents <= context.input.budgetCeilingCents
        };
      EOT
    }
  }
}

resource "aws_bedrockagentcore_policy" "booking_governance" {
  name             = "meridian_booking_governance"
  policy_engine_id = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
  validation_mode  = "FAIL_ON_ANY_FINDINGS"
  description      = "A held booking is confirmed only after the traveler confirmed it and only when its total is within the traveler's saved budget ceiling."

  definition {
    cedar {
      statement = <<-EOT
        permit(principal, action == AgentCore::Action::"MeridianHolds___confirm_booking", resource == AgentCore::Gateway::"${local.gateway_arn}") when {
          context.input.travelerConfirmed == true &&
          context.input.totalCents <= context.input.budgetCeilingCents
        };
      EOT
    }
  }
}

resource "aws_bedrockagentcore_policy" "release_governance" {
  name             = "meridian_release_governance"
  policy_engine_id = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
  validation_mode  = "FAIL_ON_ANY_FINDINGS"
  description      = "A hold is released only when the call names a hold request and a journey. The holds Lambda checks that the hold exists and belongs to the pinned traveler, because Cedar sees arguments, not rows."

  definition {
    cedar {
      statement = <<-EOT
        permit(principal, action == AgentCore::Action::"MeridianHolds___release_hold", resource == AgentCore::Gateway::"${local.gateway_arn}") when {
          context.input.holdRequestId != "" &&
          context.input.journeyId != ""
        };
      EOT
    }
  }
}

# Used only when MERIDIAN_AGENTCORE_AUTH=jwt: a governed action runs only when
# its travelerId equals the traveler_id claim of the signed-in caller's token.
resource "aws_bedrockagentcore_policy" "traveler_binding" {
  name             = "meridian_traveler_binding"
  policy_engine_id = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
  validation_mode  = "FAIL_ON_ANY_FINDINGS"
  description      = "A hold, a booking, a release or a loyalty read runs only when its travelerId equals the traveler_id claim of the signed-in caller's access token."

  count = var.auth_mode == "jwt" ? 1 : 0

  definition {
    cedar {
      statement = <<-EOT
        forbid(principal is AgentCore::OAuthUser, action in [
          AgentCore::Action::"MeridianHolds___loyalty_balance",
          AgentCore::Action::"MeridianHolds___create_courtesy_hold",
          AgentCore::Action::"MeridianHolds___confirm_booking",
          AgentCore::Action::"MeridianHolds___release_hold"
        ], resource == AgentCore::Gateway::"${local.gateway_arn}") unless {
          principal.hasTag("traveler_id") &&
          context.input has travelerId &&
          principal.getTag("traveler_id") != "" &&
          principal.getTag("traveler_id") == context.input.travelerId &&
          principal.hasTag("sub") &&
          context.input has verifiedSubject &&
          principal.getTag("sub") != "" &&
          principal.getTag("sub") == context.input.verifiedSubject
        };
      EOT
    }
  }
}
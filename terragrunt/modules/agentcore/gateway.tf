# ---------------------------------------------------------------------------
# The Meridian Gateway: one MCP gateway whose targets are the catalog and
# holds Lambdas, governed by a Cedar policy engine in ENFORCE mode.
#
# Mirrors agentcore.template.json: agentCoreGateways[0] (name, targets,
# AWS_IAM or CUSTOM_JWT authorizer, semantic search) plus policyEngines[0]
# (MeridianGovernance, five Cedar policies - see policies.tf).
#
# Creation order avoids the gateway <-> policy-engine cycle:
#   policy engine -> gateway (references the engine) -> policies (name the
#   gateway ARN, hang off the engine).
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "gateway_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "gateway" {
  name               = "${var.name_prefix}-agentcore-gateway"
  assume_role_policy = data.aws_iam_policy_document.gateway_assume.json

  tags = {
    Name = "${var.name_prefix}-agentcore-gateway"
  }
}

# The gateway invokes the two tool Lambdas.
data "aws_iam_policy_document" "gateway_invoke_tools" {
  statement {
    sid     = "InvokeToolLambdas"
    actions = ["lambda:InvokeFunction"]

    resources = [
      aws_lambda_function.catalog_tools.arn,
      aws_lambda_function.holds_tools.arn,
    ]
  }
}

resource "aws_iam_role_policy" "gateway_invoke_tools" {
  name   = "invoke-tool-lambdas"
  role   = aws_iam_role.gateway.id
  policy = data.aws_iam_policy_document.gateway_invoke_tools.json
}

# ---------------------------------------------------------------------------
# Policy engine (Cedar policies live in policies.tf)
# ---------------------------------------------------------------------------

resource "aws_bedrockagentcore_policy_engine" "governance" {
  name        = "MeridianGovernance"
  description = "Cedar policies over the Meridian gateway tools. Default deny. Holds and confirmations need traveler confirmation and stay within budget."
}

# ---------------------------------------------------------------------------
# Gateway
# ---------------------------------------------------------------------------

resource "aws_bedrockagentcore_gateway" "main" {
  name        = var.gateway_name
  description = "Governed tool gateway for the Meridian concierge: catalog reads and holds, decided by Cedar"
  role_arn    = aws_iam_role.gateway.arn

  # iam mode trusts the workload identity; jwt mode verifies the signed-in
  # traveler's Cognito access token with its own JWT authorizer.
  authorizer_type = var.auth_mode == "jwt" ? "CUSTOM_JWT" : "AWS_IAM"

  dynamic "authorizer_configuration" {
    for_each = var.auth_mode == "jwt" ? [1] : []
    content {
      custom_jwt_authorizer {
        discovery_url    = local.cognito_discovery_url
        allowed_audience = [var.cognito_app_client_id]
        allowed_clients  = [var.cognito_app_client_id]
      }
    }
  }

  protocol_type = "MCP"

  protocol_configuration {
    mcp {
      # enableSemanticSearch in the template.
      search_type = "SEMANTIC"
    }
  }

  policy_engine_configuration {
    arn  = aws_bedrockagentcore_policy_engine.governance.policy_engine_arn
    mode = "ENFORCE"
  }

  tags = {
    Name = var.gateway_name
  }
}

# ---------------------------------------------------------------------------
# Targets: one gateway target per tool.
#
# The provider allows a single tool_schema block (one inline_payload, one
# tool) per aws_bedrockagentcore_gateway_target, so each tool in the catalog
# and holds Lambdas gets its own target. The gateway's SEMANTIC search
# merges them into one tool listing. Tool names, descriptions and parameters
# come from each Lambda's tool-schema.json.
# ---------------------------------------------------------------------------
# --- target: search_trips ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "catalog_search_trips" {
  name               = "MeridianCatalogSearchTrips"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Search the trip catalog by type, price ceiling and text, cheapest first, ties by package id."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.catalog_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "search_trips"
            description = "Search the trip catalog by type, price ceiling and text, cheapest first, ties by package id."

            input_schema {
              type = "object"

              property {
                name        = "trip_type"
                type        = "string"
                description = "Exact trip type, for example City Breaks."
              }
              property {
                name        = "max_price_per_person"
                type        = "number"
                description = "Highest price per traveler to include."
              }
              property {
                name        = "limit"
                type        = "integer"
                description = "Number of trips to return, clamped to 1 through 20. Default 5."
              }
              property {
                name        = "text"
                type        = "string"
                description = "Words to look for in a trip's name, description, operator, destination or trip type. The Phase 1 and 2 fallback when no trip type matched."
              }
            }
          }
        }
      }
    }
  }
}

# --- target: compare_packages ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "catalog_compare_packages" {
  name               = "MeridianCatalogComparePackages"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Return rows comparing up to four trip packages side by side."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.catalog_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "compare_packages"
            description = "Return rows comparing up to four trip packages side by side."

            input_schema {
              type = "object"

              property {
                name        = "package_ids"
                type        = "array"
                description = "List of package_id strings, for example CTY-002."
                required    = true

                items {
                  type = "string"
                }
              }
            }
          }
        }
      }
    }
  }
}

# --- target: price_range ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "catalog_price_range" {
  name               = "MeridianCatalogPriceRange"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Return the price range (low / average / high) for a destination."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.catalog_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "price_range"
            description = "Return the price range (low / average / high) for a destination."

            input_schema {
              type = "object"

              property {
                name        = "destination"
                type        = "string"
                description = "Destination city or area to price."
                required    = true
              }
            }
          }
        }
      }
    }
  }
}

# --- target: region_inventory ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "catalog_region_inventory" {
  name               = "MeridianCatalogRegionInventory"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Return how many distinct trip packages a traveler can choose from in a region."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.catalog_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "region_inventory"
            description = "Return how many distinct trip packages a traveler can choose from in a region."

            input_schema {
              type = "object"

              property {
                name        = "region"
                type        = "string"
                description = "Region name, for example Asia."
                required    = true
              }
              property {
                name        = "trip_type"
                type        = "string"
                description = "Exact trip type filter, for example City Breaks."
              }
            }
          }
        }
      }
    }
  }
}

# --- target: currency_convert ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "catalog_currency_convert" {
  name               = "MeridianCatalogCurrencyConvert"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Convert an amount between supported currencies using indicative rates."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.catalog_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "currency_convert"
            description = "Convert an amount between supported currencies using indicative rates."

            input_schema {
              type = "object"

              property {
                name        = "amount"
                type        = "number"
                description = "Amount to convert."
                required    = true
              }
              property {
                name        = "from_currency"
                type        = "string"
                description = "Source currency code, for example USD."
                required    = true
              }
              property {
                name        = "to_currency"
                type        = "string"
                description = "Target currency code, for example EUR."
                required    = true
              }
            }
          }
        }
      }
    }
  }
}

# --- target: hybrid_trip_search ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "catalog_hybrid_trip_search" {
  name               = "MeridianCatalogHybridTripSearch"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Search trip packages by meaning and by words, then rerank the candidates."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.catalog_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "hybrid_trip_search"
            description = "Search trip packages by meaning and by words, then rerank the candidates."

            input_schema {
              type = "object"

              property {
                name        = "query"
                type        = "string"
                description = "Natural-language trip query. Explicit minus terms apply to both candidate sources."
                required    = true
              }
              property {
                name        = "limit"
                type        = "integer"
                description = "Number of trips to return, clamped to 1 through 20. Default 5."
              }
            }
          }
        }
      }
    }
  }
}

# --- target: get_package_details ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "holds_get_package_details" {
  name               = "MeridianHoldsGetPackageDetails"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Read one Meridian trip package with its live durations, availability and highlights."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.holds_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "get_package_details"
            description = "Read one Meridian trip package with its live durations, availability and highlights."

            input_schema {
              type = "object"

              property {
                name        = "packageId"
                type        = "string"
                description = "Catalog package id, for example CTY-002."
                required    = true
              }
            }
          }
        }
      }
    }
  }
}

# --- target: loyalty_balance ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "holds_loyalty_balance" {
  name               = "MeridianHoldsLoyaltyBalance"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Read the authorized traveler's loyalty points balance and tier for one program from the traveler's own saved profile. The platform pins the traveler."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.holds_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "loyalty_balance"
            description = "Read the authorized traveler's loyalty points balance and tier for one program from the traveler's own saved profile. The platform pins the traveler."

            input_schema {
              type = "object"

              property {
                name        = "travelerId"
                type        = "string"
                description = "Traveler id. The platform pins this to the authorized traveler."
                required    = true
              }
              property {
                name        = "program"
                type        = "string"
                description = "Loyalty program name, for example Marriott Bonvoy."
                required    = true
              }
              property {
                name        = "verifiedSubject"
                type        = "string"
                description = "Verified JWT subject, pinned by the Runtime and Gateway. Never supplied by the model."
              }
              property {
                name        = "authorizationRef"
                type        = "string"
                description = "Correlation reference for the identity binding; application evidence, not a Cedar receipt."
              }
            }
          }
        }
      }
    }
  }
}

# --- target: create_courtesy_hold ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "holds_create_courtesy_hold" {
  name               = "MeridianHoldsCreateCourtesyHold"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Place a courtesy hold on one package duration for the authorized traveler. No payment. Cedar policy decides on the arguments before this runs."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.holds_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "create_courtesy_hold"
            description = "Place a courtesy hold on one package duration for the authorized traveler. No payment. Cedar policy decides on the arguments before this runs."

            input_schema {
              type = "object"

              property {
                name        = "travelerId"
                type        = "string"
                description = "Traveler id. The platform pins this to the authorized traveler."
                required    = true
              }
              property {
                name        = "packageId"
                type        = "string"
                description = "Catalog package id from the search results."
                required    = true
              }
              property {
                name        = "duration"
                type        = "string"
                description = "Duration label exactly as the catalog publishes it, for example 7 nights."
                required    = true
              }
              property {
                name        = "travelers"
                type        = "integer"
                description = "Number of travelers on the hold, between 1 and 12."
                required    = true
              }
              property {
                name        = "unitPriceCents"
                type        = "integer"
                description = "Price per traveler in cents from the catalog, at least 1."
                required    = true
              }
              property {
                name        = "totalCents"
                type        = "integer"
                description = "unitPriceCents multiplied by travelers, at least 1."
                required    = true
              }
              property {
                name        = "holdMinutes"
                type        = "integer"
                description = "How long the hold lasts, 1 to 720. 720 is twelve hours."
                required    = true
              }
              property {
                name        = "travelerConfirmed"
                type        = "boolean"
                description = "Set by the platform from the traveler's confirmation, never by the model."
                required    = true
              }
              property {
                name        = "budgetCeilingCents"
                type        = "integer"
                description = "The traveler's saved budget ceiling in cents, set by the platform."
                required    = true
              }
              property {
                name        = "journeyRef"
                type        = "string"
                description = "Stable journey reference for replay, set by the platform."
                required    = true
              }
              property {
                name        = "holdRequestId"
                type        = "string"
                description = "Optional. A caller that saved its own hold intent passes its request id so a resumed run replays the same booking."
              }
              property {
                name        = "bookingId"
                type        = "string"
                description = "Optional. The booking id the caller saved for this request."
              }
              property {
                name        = "executionId"
                type        = "string"
                description = "Optional. A workflow worker's execution id; the hold is written only while that worker still holds its lease."
              }
              property {
                name        = "verifiedSubject"
                type        = "string"
                description = "Verified JWT subject, pinned by the Runtime and Gateway. Never supplied by the model."
              }
              property {
                name        = "authorizationRef"
                type        = "string"
                description = "Correlation reference for the identity binding; application evidence, not a Cedar receipt."
              }
            }
          }
        }
      }
    }
  }
}

# --- target: confirm_booking ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "holds_confirm_booking" {
  name               = "MeridianHoldsConfirmBooking"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Confirm the traveler's held booking. Books catalog inventory in the Meridian database only; no supplier, no payment. Cedar policy decides on the arguments before this runs."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.holds_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "confirm_booking"
            description = "Confirm the traveler's held booking. Books catalog inventory in the Meridian database only; no supplier, no payment. Cedar policy decides on the arguments before this runs."

            input_schema {
              type = "object"

              property {
                name        = "travelerId"
                type        = "string"
                description = "Traveler id. The platform pins this to the authorized traveler."
                required    = true
              }
              property {
                name        = "bookingId"
                type        = "string"
                description = "The held booking id from the hold receipt."
                required    = true
              }
              property {
                name        = "totalCents"
                type        = "integer"
                description = "The booking total in cents as Aurora holds it, set by the platform."
                required    = true
              }
              property {
                name        = "travelerConfirmed"
                type        = "boolean"
                description = "Set by the platform from the traveler's confirmation, never by the model."
                required    = true
              }
              property {
                name        = "budgetCeilingCents"
                type        = "integer"
                description = "The traveler's saved budget ceiling in cents, set by the platform."
                required    = true
              }
              property {
                name        = "journeyRef"
                type        = "string"
                description = "Stable journey reference for the audit trail, set by the platform."
                required    = true
              }
              property {
                name        = "verifiedSubject"
                type        = "string"
                description = "Verified JWT subject, pinned by the Runtime and Gateway. Never supplied by the model."
              }
              property {
                name        = "authorizationRef"
                type        = "string"
                description = "Correlation reference for the identity binding; application evidence, not a Cedar receipt."
              }
            }
          }
        }
      }
    }
  }
}

# --- target: release_hold ----------------------------------------------------------------
resource "aws_bedrockagentcore_gateway_target" "holds_release_hold" {
  name               = "MeridianHoldsReleaseHold"
  gateway_identifier = aws_bedrockagentcore_gateway.main.gateway_id
  description        = "Release the traveler's own courtesy hold so its places return to the catalog. Cedar policy decides before this runs."

  credential_provider_configuration {
    gateway_iam_role {}
  }

  target_configuration {
    mcp {
      lambda {
        lambda_arn = aws_lambda_function.holds_tools.arn

        # One tool per target: the provider allows a single tool_schema block
        # (one inline_payload) per gateway target.
        tool_schema {
          inline_payload {
            name        = "release_hold"
            description = "Release the traveler's own courtesy hold so its places return to the catalog. Cedar policy decides before this runs."

            input_schema {
              type = "object"

              property {
                name        = "travelerId"
                type        = "string"
                description = "Traveler id. The platform pins this to the authorized traveler."
                required    = true
              }
              property {
                name        = "holdRequestId"
                type        = "string"
                description = "The hold request id the hold was placed under."
                required    = true
              }
              property {
                name        = "journeyId"
                type        = "string"
                description = "The journey id from the hold receipt."
                required    = true
              }
              property {
                name        = "executionId"
                type        = "string"
                description = "Optional. A workflow worker's execution id; the hold is released only while that worker still holds its lease."
              }
              property {
                name        = "verifiedSubject"
                type        = "string"
                description = "Verified JWT subject, pinned by the Runtime and Gateway. Never supplied by the model."
              }
              property {
                name        = "authorizationRef"
                type        = "string"
                description = "Correlation reference for the identity binding; application evidence, not a Cedar receipt."
              }
            }
          }
        }
      }
    }
  }
}

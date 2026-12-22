#!/usr/bin/env bash
# Gateway tests with a real Keycloak token. Needs the stack running: docker compose up -d
# Usage: scripts/gateway-test.sh   (override with GATEWAY_URL, KEYCLOAK_URL, CLIENT_ID, CLIENT_SECRET)
set -uo pipefail

GATEWAY_URL="${GATEWAY_URL:-http://localhost:9000}"
KEYCLOAK_URL="${KEYCLOAK_URL:-http://localhost:8181}"
REALM_URL="$KEYCLOAK_URL/realms/spring-microservices-security-realm"
CLIENT_ID="${CLIENT_ID:-spring-cloud-client}"
# local-dev-only secret from docker/keycloak/realms/, never valid outside docker-compose
CLIENT_SECRET="${CLIENT_SECRET:-local-dev-only-spring-cloud-client-secret}"

RUN_ID="gwtest-$(date +%s)-$$"
SKU="$RUN_ID-sku"
PRODUCT_ID=""
PASS=0
FAIL=0

# check <name> <expected status> <curl args...>; leaves the body in $BODY
check() {
  local name="$1" expected="$2"; shift 2
  local out status
  out=$(curl -s -w $'\n%{http_code}' "$@")
  status="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
  if [[ "$status" == "$expected" ]]; then
    PASS=$((PASS + 1)); echo "PASS  $name ($status)"
  else
    FAIL=$((FAIL + 1)); echo "FAIL  $name: expected $expected, got $status  ${BODY:0:200}"
  fi
}

cleanup() {
  [[ -n "${TOKEN:-}" ]] || return 0
  echo "-- cleanup"
  [[ -n "$PRODUCT_ID" ]] && check "delete product" 204 -X DELETE "$GATEWAY_URL/api/product/$PRODUCT_ID" -H "$AUTH"
  check "delete inventory" 204 -X DELETE "$GATEWAY_URL/api/inventory/$SKU" -H "$AUTH"
  echo "-- $PASS passed, $FAIL failed"
  [[ $FAIL -eq 0 ]]
}
trap 'rc=$?; cleanup || rc=1; exit $rc' EXIT

echo "-- waiting for Keycloak realm"
for _ in $(seq 1 60); do
  [[ "$(curl -s -o /dev/null -w '%{http_code}' "$REALM_URL")" == 200 ]] && break
  sleep 2
done
[[ "$(curl -s -o /dev/null -w '%{http_code}' "$REALM_URL")" == 200 ]] || { echo "FAIL  realm not reachable at $REALM_URL"; exit 1; }

TOKEN=$(curl -s -X POST "$REALM_URL/protocol/openid-connect/token" \
  -d grant_type=client_credentials -d "client_id=$CLIENT_ID" -d "client_secret=$CLIENT_SECRET" | jq -r '.access_token // empty')
[[ -n "$TOKEN" ]] || { echo "FAIL  could not get token from Keycloak (check CLIENT_ID/CLIENT_SECRET)"; exit 1; }
AUTH="Authorization: Bearer $TOKEN"
JSON="Content-Type: application/json"
echo "PASS  got token"

echo "-- auth"
for route in product order inventory; do
  check "no token /api/$route" 401 "$GATEWAY_URL/api/$route"
done
check "invalid token" 401 "$GATEWAY_URL/api/product" -H "Authorization: Bearer garbage"

echo "-- product"
check "create product" 201 -X POST "$GATEWAY_URL/api/product" -H "$AUTH" -H "$JSON" \
  -d "{\"name\":\"$RUN_ID\",\"description\":\"gateway test\",\"price\":10}"
PRODUCT_ID=$(jq -r '.id // empty' <<<"$BODY" 2>/dev/null)
check "get product" 200 "$GATEWAY_URL/api/product/$PRODUCT_ID" -H "$AUTH"
check "product not found" 404 "$GATEWAY_URL/api/product/invalid-id" -H "$AUTH"

echo "-- inventory"
check "create inventory" 201 -X POST "$GATEWAY_URL/api/inventory" -H "$AUTH" -H "$JSON" -d "{\"skuCode\":\"$SKU\",\"quantity\":10}"
check "duplicate inventory" 409 -X POST "$GATEWAY_URL/api/inventory" -H "$AUTH" -H "$JSON" -d "{\"skuCode\":\"$SKU\",\"quantity\":10}"
check "stock check" 200 "$GATEWAY_URL/api/inventory?sku-code=$SKU" -H "$AUTH"

echo "-- order"
check "place order" 201 -X POST "$GATEWAY_URL/api/order" -H "$AUTH" -H "$JSON" \
  -d "{\"orderLineItemsDtoList\":[{\"skuCode\":\"$SKU\",\"price\":10,\"quantity\":1}]}"
check "insufficient stock" 409 -X POST "$GATEWAY_URL/api/order" -H "$AUTH" -H "$JSON" \
  -d "{\"orderLineItemsDtoList\":[{\"skuCode\":\"$RUN_ID-missing\",\"price\":10,\"quantity\":1}]}"

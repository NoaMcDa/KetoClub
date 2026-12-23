#!/usr/bin/env bash
# Installs the cost cap (#666): a monthly budget on the project with email
# alerts at 50%, 90% and 100%, its Pub/Sub topic, and the kill switch, a
# Cloud Run function that acts when the month's cost reaches the budget.
# Safe to run again: it updates what exists. Run from Cloud Shell after
# deploy_service.sh.
#
#   deploy/cloud-run/install_cost_cap.sh                 # $10 a month (D60)
#   BUDGET_AMOUNT=15 deploy/cloud-run/install_cost_cap.sh  # another amount
#
# BUDGET_AMOUNT and BUDGET_CURRENCY default to the owner's choice of
# 2026-12-16 (config.sh): 10 USD a month. A budget is kept in the billing
# account's own currency, so a USD budget on an account billed in another
# currency stops here: give the amount in that currency, e.g.
#   BUDGET_CURRENCY=ILS BUDGET_AMOUNT=37 deploy/cloud-run/install_cost_cap.sh
#
# KILL_SWITCH_MODE (config.sh) is close-service unless set: at 100% the
# switch shuts the service down, reversibly, and billing stays linked (the
# owner's choice, D60).
#   KILL_SWITCH_MODE=disable-billing KILL_SWITCH_DRY_RUN=true ...
# installs Google's documented switch in dry run instead; the owner decided
# against it. Test it with test_cost_cap.sh, then run again with
# KILL_SWITCH_DRY_RUN=false and CONFIRM_DISABLE_BILLING=yes.
#
# Needs: Owner (or Editor plus Project IAM Admin) on the project, and
# Billing Account Administrator or Billing Account Costs Manager on the
# billing account, to create the budget.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
require_project

[[ "${BUDGET_AMOUNT}" =~ ^[0-9]+(\.[0-9]{1,2})?$ ]] ||
  die "BUDGET_AMOUNT must be a plain number such as 10 or 12.50 (no currency sign)"
[[ "${BUDGET_CURRENCY}" =~ ^[A-Z]{3}$ ]] ||
  die "BUDGET_CURRENCY must be a three-letter currency code such as USD"
case "${KILL_SWITCH_MODE}" in
close-service) ;;
disable-billing)
  if [[ "${KILL_SWITCH_DRY_RUN}" == "false" && "${CONFIRM_DISABLE_BILLING:-}" != "yes" ]]; then
    die "disable-billing stops every paid service in ${PROJECT_ID} and may delete resources for good;
       install it with KILL_SWITCH_DRY_RUN=true first, test it, then rerun with CONFIRM_DISABLE_BILLING=yes"
  fi
  ;;
*) die "KILL_SWITCH_MODE must be close-service or disable-billing" ;;
esac

account="$(billing_account)"
[[ -n "${account}" ]] || die "project ${PROJECT_ID} has no billing account"
account_id="${account#billingAccounts/}"
currency="$(gcloud billing accounts describe "${account_id}" --format 'value(currencyCode)' 2>/dev/null || true)"
if [[ -z "${currency}" ]]; then
  warn "could not read the billing account's currency; the budget is ${BUDGET_AMOUNT} in it, which this script takes to be ${BUDGET_CURRENCY}"
  currency="${BUDGET_CURRENCY}"
elif [[ "${currency}" != "${BUDGET_CURRENCY}" ]]; then
  die "the billing account bills in ${currency}, and a budget is kept in its account's currency;
       the budget is ${BUDGET_AMOUNT} ${BUDGET_CURRENCY}: rerun with BUDGET_CURRENCY=${currency}
       and BUDGET_AMOUNT set to that amount in ${currency}"
fi
gcloud run services describe "${SERVICE}" --project "${PROJECT_ID}" \
  --region "${REGION}" --format 'value(metadata.name)' >/dev/null 2>&1 ||
  die "service ${SERVICE} not found in ${REGION}: run deploy_service.sh first"

say "budget topic ${BUDGET_TOPIC}"
if gcloud pubsub topics describe "${BUDGET_TOPIC}" --project "${PROJECT_ID}" >/dev/null 2>&1; then
  echo "topic exists"
else
  gcloud pubsub topics create "${BUDGET_TOPIC}" --project "${PROJECT_ID}"
fi
# Cloud Billing publishes as this account; the console grants it when a
# topic is connected there, so grant it here too.
gcloud pubsub topics add-iam-policy-binding "${BUDGET_TOPIC}" --project "${PROJECT_ID}" \
  --member serviceAccount:billing-budget-alert@system.gserviceaccount.com \
  --role roles/pubsub.publisher --format none ||
  warn "could not grant Cloud Billing publish access on the topic; connect the topic to the budget in the console (docs/DEPLOY_CLOUD_RUN.md, step 6)"

say "the kill switch's identities"
ensure_service_account "${CAP_SA_NAME}" "KetoClub cost cap (kill switch)"
ensure_service_account "${BUILDER_SA_NAME}" "KetoClub function builder"
# The builder needs exactly these to build a function from source
# (https://docs.cloud.google.com/functions/docs/securing/build-custom-sa).
for role in roles/logging.logWriter roles/artifactregistry.writer roles/storage.objectViewer; do
  grant_project_role "serviceAccount:${BUILDER_SA}" "${role}"
done
# close-service: change who may invoke this one service, nothing else in
# the project. run.admin is the narrowest predefined role that can set a
# service's IAM policy, granted on the service only.
gcloud run services add-iam-policy-binding "${SERVICE}" --project "${PROJECT_ID}" \
  --region "${REGION}" --member "serviceAccount:${CAP_SA}" \
  --role roles/run.admin --format none
if [[ "${KILL_SWITCH_MODE}" == "disable-billing" ]]; then
  # Unlinking billing needs Project Billing Manager and Project Browser on
  # the project (https://docs.cloud.google.com/billing/docs/how-to/modify-project);
  # narrower than Google's sample, which grants Billing Account Administrator.
  grant_project_role "serviceAccount:${CAP_SA}" roles/billing.projectManager
  grant_project_role "serviceAccount:${CAP_SA}" roles/browser
fi

say "deploying the kill switch (${KILL_SWITCH_MODE}, dry run ${KILL_SWITCH_DRY_RUN})"
gcloud functions deploy "${KILL_SWITCH_FUNCTION}" \
  --project "${PROJECT_ID}" \
  --region "${FUNCTION_REGION}" \
  --gen2 \
  --runtime python312 \
  --source "${DEPLOY_DIR}/kill_switch" \
  --entry-point on_budget_notification \
  --trigger-topic "${BUDGET_TOPIC}" \
  --service-account "${CAP_SA}" \
  --trigger-service-account "${CAP_SA}" \
  --build-service-account "projects/${PROJECT_ID}/serviceAccounts/${BUILDER_SA}" \
  --memory 256Mi \
  --max-instances 1 \
  --timeout 60s \
  --no-allow-unauthenticated \
  --set-env-vars "KILL_SWITCH_MODE=${KILL_SWITCH_MODE},KILL_SWITCH_DRY_RUN=${KILL_SWITCH_DRY_RUN},TARGET_PROJECT=${PROJECT_ID},TARGET_REGION=${REGION},TARGET_SERVICE=${SERVICE}"
# The trigger delivers each message as this account.
gcloud functions add-invoker-policy-binding "${KILL_SWITCH_FUNCTION}" \
  --project "${PROJECT_ID}" --region "${FUNCTION_REGION}" \
  --member "serviceAccount:${CAP_SA}" --format none

say "budget ${BUDGET_NAME}: ${BUDGET_AMOUNT} ${currency} a month"
budget_flags=(
  --billing-account "${account_id}"
  --display-name "${BUDGET_NAME}"
  --budget-amount "${BUDGET_AMOUNT}"
  --filter-projects "projects/${PROJECT_ID}"
  --credit-types-treatment include-all-credits
  --notifications-rule-pubsub-topic "projects/${PROJECT_ID}/topics/${BUDGET_TOPIC}"
  --billing-project "${PROJECT_ID}"
)
# The owner's email channel (alerts_setup.sh, D52), once it exists, so a
# rerun of this script keeps her budget emails.
channel="$(owner_alert_channel)"
if [[ -n "${channel}" ]]; then
  budget_flags+=(--notifications-rule-monitoring-notification-channels "${channel}")
fi
existing="$(gcloud billing budgets list --billing-account "${account_id}" \
  --billing-project "${PROJECT_ID}" \
  --filter "displayName=${BUDGET_NAME}" --format 'value(name)' | head -n 1)"
if [[ -n "${existing}" ]]; then
  gcloud billing budgets update "${existing##*/}" "${budget_flags[@]}" \
    --clear-threshold-rules \
    --add-threshold-rule percent=0.50 \
    --add-threshold-rule percent=0.90 \
    --add-threshold-rule percent=1.00
else
  gcloud billing budgets create "${budget_flags[@]}" \
    --calendar-period month \
    --threshold-rule percent=0.50 \
    --threshold-rule percent=0.90 \
    --threshold-rule percent=1.00
fi

say "installed"
dry_note=""
if [[ "${KILL_SWITCH_DRY_RUN}" == "true" ]]; then
  dry_note=" (dry run: it only logs)"
fi
action="${KILL_SWITCH_MODE}"
if [[ "${KILL_SWITCH_MODE}" == "close-service" ]]; then
  action="close-service: it shuts ${SERVICE} down until reopen_service.sh"
fi
cat <<EOF
Emails go to the billing account's administrators and users at 50%, 90% and
100% of ${BUDGET_AMOUNT} ${currency}, and to the owner's channel once
alerts_setup.sh has made it. At 100% the kill switch runs
${action}${dry_note}.
The first notification can take several hours to arrive; then:
  gcloud functions logs read ${KILL_SWITCH_FUNCTION} --region ${FUNCTION_REGION} --project ${PROJECT_ID}
should show "under budget: ...". Test the switch now with
  deploy/cloud-run/test_cost_cap.sh
EOF

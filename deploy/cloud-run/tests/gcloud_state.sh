# shellcheck shell=bash
# A project that remembers, for cloud_setup.sh's tests (#834). Sourced by
# tests/fakes/gcloud when $FAKE_STATE names a file: every command that
# changes something is kept there, and a read is answered from it. A read it
# does not know falls through to the stand-in's fixed answers.
call="$*"
made() { grep -qE -- "$1" "${FAKE_STATE}"; }
# Exits with success only when a command matching $1 ran, printing $2.
answer_if_made() {
  made "$1" || exit 1
  [[ -z "${2:-}" ]] || echo "$2"
  exit 0
}
# A command that fails its first time only, as at a new project.
if [[ -n "${FAKE_FAIL_ONCE:-}" && "${call}" == *"${FAKE_FAIL_ONCE}"* ]] && ! made "^failed once$"; then
  echo "failed once" >>"${FAKE_STATE}"
  exit 1
fi
if [[ -n "${FAKE_NO_COUNT:-}" && "${call}" == "monitoring policies create "*too-many* ]]; then exit 1; fi
if [[ -n "${FAKE_FAIL:-}" && "${call}" == *"${FAKE_FAIL}"* ]]; then
  echo "the stand-in was told to fail" >&2
  exit 1
fi
if [[ "${call}" =~ (^|\ )(create|create-oidc|update|update-oidc|enable|link|deploy|undelete|add-iam-policy-binding|add-invoker-policy-binding|set-cleanup-policies)\  ]]; then
  if [[ "${call}" == *billing-budget-alert* && -n "${FAKE_NO_PUBLISHER:-}" ]]; then exit 1; fi
  echo "${call}" >>"${FAKE_STATE}"
fi
case "${call}" in
"config get-value project"*) exit 0 ;;
"projects describe "*)
  [[ " ${FAKE_PROJECTS:-} " != *" $3 "* ]] || { echo 123456789 && exit 0; }
  answer_if_made "^projects create $3 " 123456789
  ;;
"billing projects describe ${WEB_PROJECT:-test-web} "*)
  case "${FAKE_WEB_BILLING:-none}" in
  none) echo '{"billingAccountName": "", "billingEnabled": false}' ;;
  linked) echo '{"billingAccountName": "billingAccounts/X", "billingEnabled": true}' ;;
  closed) echo '{"billingAccountName": "billingAccounts/X", "billingEnabled": false}' ;;
  *) exit 1 ;;
  esac
  exit 0
  ;;
"billing projects describe "*)
  if made "^billing projects link $4 "; then echo "billingAccounts/AAAAAA-BBBBBB-CCCCCC"; fi
  exit 0
  ;;
"billing accounts list"*) printf 'AAAAAA-BBBBBB-CCCCCC\tMy card\n' && exit 0 ;;
"billing budgets list"*monitoringNotificationChannels*)
  if made "^billing budgets (create|update) .*notification-channels"; then echo c-new; fi
  exit 0
  ;;
"billing budgets list"*)
  if made "^billing budgets create "; then printf '%s\t%s\n' "billingAccounts/AAAAAA-BBBBBB-CCCCCC/budgets/b-1" projects/123456789; fi
  exit 0
  ;;
"pubsub topics describe "*) answer_if_made "^pubsub topics create $4 " ;;
"functions describe "*)
  [[ -z "${FAKE_NO_FUNCTION:-}" ]] || exit 1
  answer_if_made "^functions deploy $3 " "ACTIVE KILL_SWITCH_DRY_RUN=false;KILL_SWITCH_MODE=close-service"
  ;;
"run services get-iam-policy ketoclub-cost-cap "*) answer_if_made "^functions add-invoker-policy-binding " roles/run.invoker ;;
*" get-iam-policy "*bindings.members=*)
  member="${call##*bindings.members=\"}" && member="${member%%\"*}"
  role="${call##*bindings.role=\"}" && role="${role%%\"*}"
  before="${call%% get-iam-policy *}" && after="${call#* get-iam-policy }"
  answer_if_made "^${before} add-iam-policy-binding ${after%% *} .*--member ${member} --role ${role}( |$)" "${role}"
  ;;
"artifacts repositories describe "*) answer_if_made "^artifacts repositories create $4 " ;;
"iam service-accounts describe "*) answer_if_made "^iam service-accounts create ${4%%@*} " ;;
"iam roles describe "*) answer_if_made "^iam roles create $4 " ;;
"iam workload-identity-pools describe "*) answer_if_made "^iam workload-identity-pools create $4 " ;;
"iam workload-identity-pools providers describe "*)
  made "^iam workload-identity-pools providers create-oidc $5 " || exit 1
  echo "${FAKE_CONDITION:-$(sed -n 's/.*--attribute-condition //p' "${FAKE_STATE}" | tail -n 1)}"
  exit 0
  ;;
"firestore databases describe "*) answer_if_made "^firestore databases create --project $5 " ;;
"firestore backups schedules list "*)
  if made "^firestore backups schedules create "; then echo "x/backupSchedules/s-1"; fi
  exit 0
  ;;
"firestore indexes fields describe "*)
  made "^firestore indexes fields update $5 " || echo True
  exit 0
  ;;
"secrets describe "*) answer_if_made "^secrets create $3 " ;;
"beta monitoring channels list "*)
  if made "^beta monitoring channels create "; then echo "projects/test-server/notificationChannels/c-new"; fi
  exit 0
  ;;
"monitoring policies list "*)
  case "${call}" in
  *"429 flood"*) made "^monitoring policies create .*too-many-429" || exit 0 ;;
  *"5xx burst"*) made "^monitoring policies create .*too-many-5xx" || exit 0 ;;
  *overdue*) made "^monitoring policies create .*queue-overdue" || exit 0 ;;
  *) exit 0 ;;
  esac
  echo p-1
  exit 0
  ;;
"services list "*)
  if made "^services enable .*--project test-web .*firebasehosting.googleapis.com"; then echo firebasehosting.googleapis.com; fi
  exit 0
  ;;
esac

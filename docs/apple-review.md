# Airkeep App Review

Use the final signed build for physical-device checks and recordings. The iOS 0.5.1 (6) submission received a Guideline 2.1 request for information. Complete the fields below for each platform being submitted. [Apple review information checklist](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/)

## Verify the release

- On a clean iPhone and Mac, confirm the Hosted and self-hosted choices are visible at launch. Ask a first-time user to describe the two modes and find the printer setup instructions without help.
- Sign in to a hosted account with an existing printer and an account without a printer. Follow setup from each platform, then return to the app and confirm that the first AMS reading appears. Check agent offline, printer disconnected, waiting for the AMS, and stale readings.
- Test a self-hosted server with a trusted hostname and a non-default port, plus an IP with a matching trusted certificate. Check connection recovery with a bad address, denied Local Network access, an unreachable server, and an untrusted certificate. Cancel and retry the browser sign-in. Verify that a failed connection change leaves the existing account connected.
- Upgrade existing Hosted and self-hosted installations. Verify relaunch, an expired or revoked session, sign-out, and browser account deletion with a disposable account. Check notification opt-in, alert editing, widgets, and the Watch companion where applicable. Smoke-test iPad and Watch when included in the submission.

## Give reviewers a working account

Run these commands on the deployed host with the same Compose configuration as the live service. Use a private operator terminal. `seed-review` prints the generated email, password, and account ID once. Put the reviewer credentials in the App Review Information sign-in fields. Keep the account available throughout review and use a different account for the deletion recording.

```sh
dc=(docker compose --env-file server/.env.hosted -f server/compose.hosted.yml)
"${dc[@]}" exec -T api python hosted_admin.py seed-review
"${dc[@]}" exec -T api python hosted_admin.py refresh-review "$review_account_id"
```

Set `review_account_id` to the account ID returned by `seed-review`. Schedule the refresh command under the host's service supervisor at 30-second intervals with automatic restart on failure and log collection. The refresh uses the normal ingestion path and is restricted to active seeded review accounts. Confirm the reading stays fresh across several refreshes, then verify sign-in and alert editing from a clean install on an external network. Remove the scheduled refresh and delete the reviewer account after review concludes.

## App Review Notes draft

1. **Recordings.** Attach links or files for a screen recording captured on a physical device running the latest OS. Start before launching Airkeep. Show Hosted and self-hosted choices, hosted account registration and email verification, sign-in, printer setup, humidity and history, creating a humidity alert, and Settings → Relay → Delete account using a disposable account. Record an additional camera video showing the physical Apple device and the Bambu Lab P2S/AMS during setup and use. Include the corresponding Mac recording for a Mac submission and list the physical models, OS versions, and build numbers actually tested.
2. **Purpose and audience.** Airkeep is a utility for owners of a Bambu Lab P2S with an AMS who want to monitor the humidity around their filament. It displays AMS humidity and temperature, graphs reading history, and can alert users when humidity stays above a configured threshold.
3. **Reviewer steps.** Launch Airkeep, choose **Use Airkeep Hosted**, and select **Sign in**. Use the email and password in App Review Information. The account already has a simulated printer delivering sample AMS readings. The dashboard shows its current reading and 1-hour, 6-hour, and 24-hour history. Open Settings → Humidity alerts to create or edit a rule. The reviewer account needs no printer, VPN, or verification code. For account deletion, demonstrate with a separately created disposable account.
4. **External services.** Airkeep Hosted stores AMS history and evaluates alert rules. The Airkeep agent reads the printer over local MQTT and sends measurements to the hosted backend. The self-hosted Docker deployment reads local MQTT directly and serves the same app-facing API. Twilio Email sends signup verification codes and password reset links. Apple Push Notification service delivers opted-in alerts and updates supported Apple features. Verify these details against the submitted build and hosted deployment.
5. **Regional differences.** Confirm against the submitted storefront and hosted configuration. If verified, use “Airkeep provides the same functionality in all storefronts where it is available.” Describe any differences that apply to your submission.
6. **Third-party material.** Explain the Bambu Lab P2S and AMS references as hardware compatibility. Check the submitted listing, screenshots, video, and bundles for third-party protected material. Attach authorization documentation if applicable.

Use App Store screenshots of the app in use. Confirm all video links work from a signed-out browser and the reviewer login still works before resubmitting. [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)

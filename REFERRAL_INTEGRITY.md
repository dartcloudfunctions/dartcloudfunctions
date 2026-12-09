# Referral integrity

PromoteKit is the commission authority. A click, referral ID, zero-dollar invoice,
or paid invoice alone is not a payable commission. Approve payouts only after
matching the provider commission to captured Stripe revenue, excluding internal
QA and self-referrals, and accounting for refunds/disputes and campaign terms.

The vendor script owns the referral cookie and its expiry. URL short codes are
inputs to its tracking endpoint, not referral identifiers. Checkout reads the
live cookie and the backend drops malformed IDs and internal-domain attribution.
UUID shape validation does not prove ownership or stop forged valid IDs; provider
eligibility and Stripe reconciliation remain required.

The IntelliToggle/DartStream legacy 30% invoice-derived shadow credits are held:
the audited vendor campaign was 40%, and the local calculation had no verified
eligibility or refund/dispute reconciliation. Historical rows are preserved and
must not be used for payouts. Do not change existing campaign promises to 30%.

On September 20, 2026, provider dashboard/API access to commissions was blocked
by the free-plan limit. Do not interpret old warehouse snapshots or notifications
as current reconciliation. The approved $12 QA refund is confirmed in Stripe;
its $4.80 vendor commission reversal must still be verified through supported
vendor access. No affiliate payout is approved by these fixes.

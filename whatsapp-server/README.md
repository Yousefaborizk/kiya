# WhatsApp and Facebook gateway

Receives messages from Meta and sends the team's replies. The app calls it with the user's
Supabase login; Meta calls `/webhook` with a signed request. Anything else is refused.

## Tests

    pip install -r requirements.txt pytest
    python -m pytest

They use fake Meta and Supabase servers, so nothing real is called.

## Release order

The order matters: each step keeps working with the one before it.

1. Apply `supabase/migrations/20261230100000_kiya_messaging.sql`.
2. Release the app. It sends the login with every request; the old gateway ignores it.
   Files, delivery status and new page comments start working after step 5.
3. Set the app secret (Meta dashboard > App settings > Basic):
   `fly secrets set META_APP_SECRET=...` - without it no incoming message is accepted.
   If the app is served from another address, also set `ALLOWED_ORIGINS`.
4. Deploy the gateway: `fly deploy`.
5. In the Meta dashboard, subscribe the page to `messages`, `message_echoes`,
   `message_deliveries`, `message_reads` and `feed`, and WhatsApp to `messages`.
6. Create a new page access token and set `FACEBOOK_PAGE_ACCESS_TOKEN`. The old gateway
   could return the current one through `/posts`, so treat it as exposed.

## Limits

- One WhatsApp number and one Facebook page.
- Replies only within 24 hours of the customer's last message (a Meta rule). Starting a
  WhatsApp chat or replying later needs approved templates, which are not built.
- The sending limit is counted per server process, so it is approximate.

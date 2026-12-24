# Casa Mia

A responsive vanilla HTML/CSS/JavaScript hotel reservation system for one hotel, backed by Supabase.

## Setup

1. Create a Supabase project.
2. In **SQL Editor**, run `supabase/schema.sql`, then `supabase/policies.sql`.
3. Run `supabase/seed_categories.sql` if the room category dropdown is empty. Add actual rooms in the management Room Management page after creating your first admin.
4. Put your project URL and anon (publishable) key in `js/config.js`. Never use the service role key in browser code.
5. Serve this directory with any static web server (ES modules do not run reliably from `file://`). For example: `npx serve .` then open the local URL.

If you already ran the original schema and policies, run `supabase/migration_booking_approval.sql` once. It adds booking times and requests, updates the reservation RPC, and sends a notification when management approves or declines a pending reservation.

Run `supabase/migration_room_unavailability.sql` to enable per-room date blocks for maintenance or other unavailability and to update the booking check. Management can create and remove blocks under **Rooms & rates**; booked dates, including requests awaiting approval, are automatically reserved and shown under **Room status**. Management can still manually block dates, and the end date is treated as checkout.

Run `supabase/migration_nickname.sql` once to add the nickname field to an existing database. New registrations collect the nickname; greetings use the nickname and Philippine local time of day. Message interaction timestamps and booking timestamps display in Philippine Time (PHT).

Run `supabase/migration_profile_media.sql` once to enable guest avatar and banner uploads. It adds profile image URL fields and creates the public `casa-mia-profile-media` bucket with per-user upload/update policies. The site accepts JPG, PNG, and WebP images up to 8 MB.

Seed the three hotel categories:

```sql
insert into public.room_categories(name,description,price_per_night,max_occupancy,amenities,sort_order) values
('Standard Room','A calm, considered room with everything you need to settle in.',2800,2,array['Queen bed','Wi-Fi','Ensuite'],1),
('Deluxe Room','A little more space to stretch out, with thoughtful finishing touches.',3900,3,array['King bed','Wi-Fi','Lounge chair'],2),
('Suite','Room to make a stay of it, with a separate lounge and lovely views.',5600,4,array['King bed','Separate lounge','Wi-Fi'],3);
```

## First administrator

Register the intended management account through the site, confirm its email if Supabase requires confirmation, then run this once in the Supabase SQL Editor as project owner:

```sql
update public.profiles set role='admin' where email='manager@example.com';
```

Registration always creates a guest. There is no public path to self-assign an admin role.

## Included flows

- Guest email/password signup, login, persistent Supabase sessions, and password reset on the dedicated `accounts.html` page.
- Hotel room category presentation and date/guest booking form.
- Atomic SQL reservation creation, actual room assignment, date overlap protection, and cash/simulated payment method selection.
- Arrival and departure times, optional guest requests, and management approval before a reservation becomes confirmed.
- A dedicated management Booking requests queue with explicit Approve booking and Decline request actions; changing a request status notifies the guest.
- Persistent guest-management message threads with live replies in both interfaces.
- Guest profile details with country-code phone selection and printable receipts (browser print dialog offers Save as PDF).
- Guest reservation history and guest/admin messaging.
- Admin overview, reservation status management, room category pricing/occupancy, individual rooms, guest list, and payment monitoring.
- RLS policies and realtime publication for reservations, messages, notifications, and room category updates.

## Payment and deployment

Online payment methods are explicitly simulated. When Credit card is selected, the app asks for card type, number, and expiry to complete the demonstration flow; those fields are not stored or sent to Supabase. Use a payment gateway and server-side verification before accepting real online payments. Before public deployment, configure Supabase Auth redirect URLs and email settings, validate the SQL on a fresh project, and add appropriate hotel policy and cancellation rules.

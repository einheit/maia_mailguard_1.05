[%# The plain-text part of the quarantine digest. digest.tpl holds the mail
    headers and the HTML part; this file is the text body only, and the
    digest is sent with both. Without this file the digest is HTML only.
    Write it in UTF-8 (plain ASCII is UTF-8). Values are not HTML-escaped
    here, and the links stand on lines of their own so that mail programs
    make them clickable. -%]
Maia Mailguard Quarantine Digest

Maia Mailguard made the following decisions about your email. If it got one
wrong, open the link under the message: "Report as spam" for a delivered
message that was really spam, "Release" for a message that was quarantined
by mistake. The page that opens asks you to confirm before anything is done.

To manage your Maia Mailguard account, log in here:
[% baseurl %]/confirm.php?id=[% maia_user_id %]&euid=[% euid %]&ts=[% date | uri %]&token=[% confirm_token %]&manage=true
[% FOREACH r IN list -%]
[% FOREACH l IN r -%]
[% FOREACH l.value -%]
[% IF loop.first -%]


==== [% titles.${l.key} %] ====
[% END -%]

Received: [% received_date %]
From:     [% sender %]
Subject:  [% subject %]
[% IF l.key == 'spam' || l.key == 'ham' -%]
Score:    [% score %]
[% END -%]
[% IF l.key == 'ham' %]Report as spam[% ELSE %]Release[% END %]:
[% baseurl %]/rescue.php?id=[% maia_user_id %]&euid=[% euid %]&token=[% token %]&user_token=[% confirm_token %]&type=[% l.key %]
View:
[% baseurl %]/viewer.php?id=[% maia_user_id %]&euid=[% euid %]&token=[% token %]&user_token=[% confirm_token %]&cache_type=[% l.key %]&mail_id=[% mail_id %]
[% END -%]
[% END -%]
[% IF loop.last -%]


==== Confirm all remaining items ====

Confirms that everything else listed above was classified correctly, and
clears it from your quarantine and your list of delivered mail:
[% baseurl %]/confirm.php?id=[% maia_user_id %]&euid=[% euid %]&ts=[% date | uri %]&token=[% confirm_token %][% report_types %]
[% END -%]
[% END -%]

[% IF expiry_period -%]
Quarantined items are held for a maximum of [% expiry_period %] days before
being automatically deleted.

[% END -%]
For further information or assistance with Maia Mailguard, contact
[% admin_email %].

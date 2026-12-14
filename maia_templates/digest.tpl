To: [% recipient %]
From: Maia Mailguard <[% admin_email %]>
Reply-To: Maia Mailguard <[% admin_email %]>
[% USE formatteddate = date %]Date: [% formatteddate.format %]
Subject: Maia Mailguard Quarantine Digest
MIME-Version: 1.0
Content-Type: text/html; charset=ISO-8859-1
Content-Transfer-Encoding: 7bit

<!DOCTYPE html PUBLIC "-//W3C//DTD HTML 4.01 Transitional//EN">
<html>
<head><title>Maia Mailguard Quarantine Digest</title></head>
<body>
<div align="center">
<a href="[% baseurl %]/confirm.php?id=[% maia_user_id %]&amp;euid=[% euid %]&amp;ts=[% date | uri %]&amp;token=[% confirm_token %]&amp;manage=true">[Log in]</a> to manage your Maia Mailguard account
</div>
<div>Maia Mailguard made the following decisions about your email. If it got one wrong, use the links beside the message: <b>Report as spam</b> a delivered message that was really spam, or <b>Release</b> a message that was quarantined by mistake.</div>
[% FOREACH r IN list -%]
[% FOREACH l IN r -%]
[% FOREACH l.value -%]
[% IF loop.first -%]
<div align="center">
<table border="0" cellspacing="2" cellpadding="2" width="100%">
<tr>
<td bgcolor="#cccccc" align="center" colspan="5"><font size="5"><b>[% titles.${l.key} %]</b></font></td>
</tr>
<tr>
<th bgcolor="#cccccc">Action</th>
<th bgcolor="#cccccc">Received</th>
<th bgcolor="#cccccc">From</th>
<th bgcolor="#cccccc">Subject</th>
[% IF l.key == 'spam' || l.key == 'ham' -%]
<th bgcolor="#cccccc">Score</th>
[% END -%]
</tr>
[% END -%]
<tr>
<td bgcolor="#ffffff" align="center">
<a href="[% baseurl %]/rescue.php?id=[% maia_user_id %]&amp;euid=[% euid %]&amp;token=[% token %]&amp;user_token=[% confirm_token %]&amp;type=[% l.key %]">[% IF l.key == 'ham' %]Report as spam[% ELSE %]Release[% END %]</a><br>
<a href="[% baseurl %]/rescue.php?id=[% maia_user_id %]&amp;euid=[% euid %]&amp;token=[% token %]&amp;user_token=[% confirm_token %]&amp;type=[% l.key %]&amp;wblist=true">[% IF l.key == 'ham' %]Blacklist[% ELSE %]Whitelist[% END %]</a>
</td>
<td bgcolor="#ffffff">[% received_date | html %]</td>
<td bgcolor="#ffffff">[% sender | html %]</td>
<td bgcolor="#ffffff"><a href="[% baseurl %]/viewer.php?id=[% maia_user_id %]&amp;euid=[% euid %]&amp;token=[% token %]&amp;user_token=[% confirm_token %]&amp;cache_type=[% l.key %]&amp;mail_id=[% mail_id %]">[% subject | html %]</a></td>
[% IF l.key == 'spam' || l.key == 'ham' -%]
<td bgcolor="#ffffff">[% score | html %]</td>
[% END -%]
</tr>
[% IF loop.last -%]
</table></div><p>&nbsp;</p>
[% END -%]
[% END -%]
[% END -%]
[% IF loop.last -%]
<div align="center">
<table border="0" cellspacing="2" cellpadding="2" width="100%">
<tr>
<td bgcolor="#cccccc" align="center">
<a href="[% baseurl %]/confirm.php?id=[% maia_user_id %]&amp;euid=[% euid %]&amp;ts=[% date | uri %]&amp;token=[% confirm_token %][% report_types | html %]">[Confirm All Remaining Items]</a><br>
Confirms that everything else listed above was classified correctly, and clears it from your quarantine and your list of delivered mail.
</td>
</tr>
</table></div>
[% END -%]
[% END -%]
[% IF expiry_period -%]
<p>Quarantined items are held for a maximum of [% expiry_period | html %] days before being automatically deleted.</p>
[% END -%]
<p>For further information or assistance with Maia Mailguard, contact [% admin_email | html %].</p>
</body></html>


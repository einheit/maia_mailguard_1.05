{include file="html_head.tpl"}
{* Shown when a link in a quarantine digest is opened. The link itself changes
   nothing: the action is carried out when this form is sent. It works without
   JavaScript. *}
<div align="center">
<table border="0" cellspacing="2" cellpadding="4" width="80%">
<tr><td class="menuheader" align="center" colspan="3">{$confirm_text}</td></tr>
{if $confirm_messages}
<tr>
<td class="menuheader2">{$lang.text_received}</td>
<td class="menuheader2">{$lang.text_from}</td>
<td class="menuheader2">{$lang.text_subject}</td>
</tr>
{foreach from=$confirm_messages item=m}
<tr>
<td class="menubody">{$m.received}</td>
<td class="menubody">{$m.sender}</td>
<td class="menubody">{$m.subject}</td>
</tr>
{/foreach}
{/if}
{if $confirm_counts}
{foreach from=$confirm_counts item=c}
<tr>
<td class="menubody" align="right">{$c.count}</td>
<td class="menubody" colspan="2">{$c.label}</td>
</tr>
{/foreach}
{/if}
{if $confirm_button}
<tr><td class="menubody2" align="center" colspan="3">
{form action=$confirm_action name="digestconfirm"}
{if $confirm_wblist_label}
<p><label><input type="checkbox" name="wblist" value="true"{if $confirm_wblist_checked} checked="checked"{/if}> {$confirm_wblist_label}</label></p>
{/if}
<p><input type="submit" name="digest_confirm" value="{$confirm_button}"></p>
</form>
</td></tr>
{/if}
<tr><td class="menubody2" align="center" colspan="3"><a href="welcome.php{$sid}">{$lang.link_welcome}</a></td></tr>
</table>
</div>
{include file="html_foot.tpl"}

"""Render the HTML and plain-text versions of hosted account emails."""
from html import escape

FOOTER = 'If you didn’t request this, you can ignore this email.'


def signup_code_email(code: str, *, expires_in_minutes: int) -> dict[str, str]:
    # Keep the digits in one text node so they can be copied as a single code.
    code_html = f"""<table role="presentation" cellspacing="0" cellpadding="0" width="100%">
      <tr>
        <td align="center" bgcolor="#fff2d4"
            style="padding:17px 12px;border:1px solid #f0dcad;border-left:4px solid #ffb82e;
            border-radius:8px;color:#191a17;font:bold 32px/1.2 'Courier New',monospace;
            letter-spacing:0.12em;white-space:nowrap"><strong>{escape(code)}</strong></td>
      </tr>
    </table>"""
    return _email(
        subject='Your Airkeep verification code',
        heading='Verify your email',
        instructions='Enter this code in Airkeep to finish creating your account.',
        action_html=code_html,
        action_text=code,
        detail=f'This code expires in {expires_in_minutes} minutes and can only be used once.',
    )


def password_link_email(link: str, *, signup: bool) -> dict[str, str]:
    heading = 'Set your password' if signup else 'Reset your password'
    button = f"""<table role="presentation" cellspacing="0" cellpadding="0">
      <tr>
        <td bgcolor="#ffb82e" style="border-radius:8px">
          <a href="{escape(link, quote=True)}"
             style="display:inline-block;padding:13px 22px;border:1px solid #ffb82e;border-radius:8px;
             color:#191a17;font:bold 16px/1.3 Arial,sans-serif;text-decoration:none">{heading}</a>
        </td>
      </tr>
    </table>"""
    return _email(
        subject='Verify your Airkeep email' if signup else 'Reset your Airkeep password',
        heading=heading,
        instructions=('Verify your email and choose a password to finish setting up Airkeep.'
                      if signup else 'Use the link below to choose a new password for your Airkeep account.'),
        action_html=button,
        action_text=link,
        detail='This link expires shortly and can only be used once.',
    )


def _email(*, subject, heading, instructions, action_html, action_text, detail):
    text = '\n\n'.join((subject, instructions, action_text, detail, FOOTER))
    html = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{escape(subject)}</title>
</head>
<body style="margin:0;padding:0;background-color:#f5f0e6">
  <table role="presentation" cellspacing="0" cellpadding="0" width="100%" bgcolor="#f5f0e6">
    <tr>
      <td align="center" style="padding:32px 16px">
        <!--[if mso]><table role="presentation" width="540" cellspacing="0" cellpadding="0"><tr><td><![endif]-->
        <table role="presentation" cellspacing="0" cellpadding="0" width="100%"
               style="max-width:540px;text-align:left">
          <tr>
            <td bgcolor="#0e0f0f" style="padding:19px 24px;border-bottom:3px solid #ffb82e;
                border-radius:12px 12px 0 0;color:#f5f0e6;font:bold 26px/1.15 Georgia,serif">
              Airkeep
            </td>
          </tr>
          <tr>
            <td bgcolor="#fffdfa" style="padding:26px 24px 24px;border:1px solid #e0d8c9;
                border-top:0;border-radius:0 0 12px 12px;color:#191a17;font:16px/1.55 Arial,sans-serif">
              <h1 style="margin:0 0 10px;font:normal 30px/1.15 Georgia,serif">{escape(heading)}</h1>
              <p style="margin:0 0 20px">{escape(instructions)}</p>
              {action_html}
              <p style="margin:15px 0 0;color:#585951;font-size:14px">{escape(detail)}</p>
              <p style="margin:23px 0 0;padding-top:16px;border-top:1px solid #e0d8c9;
                  color:#585951;font-size:14px">{escape(FOOTER)}</p>
            </td>
          </tr>
        </table>
        <!--[if mso]></td></tr></table><![endif]-->
      </td>
    </tr>
  </table>
</body>
</html>"""
    return {'subject': subject, 'text': text, 'html': html}

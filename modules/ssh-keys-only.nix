# turning off PasswordAuthentication isn't enough, pam's keyboard-interactive
# still prompts for the password
{ ... }:
{
  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
    AuthenticationMethods = "publickey";
  };
}

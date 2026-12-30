# Keys

A key is for one project and one site. The value is in the Mac's Keychain. Every command finds an
always different placeholder in an environment variable; the guardian replaces it with the key only in
an authentication header, only over HTTPS and only towards that site, and forgets it at the end of the
command. If the site repeats the key in its answer, the guardian covers it; a compressed answer, where
it could not recognize the key, is blocked.

Limits: the agent can use the key for everything the key allows, and a site that returned it in another
form would reveal it. It does not work for keys written in the address, database passwords and
signatures computed by the program, such as those of AWS.

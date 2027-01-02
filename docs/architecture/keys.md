# Keys

A key is for one project and one site. The value is in the Mac's Keychain. Every command finds an
always different placeholder in an environment variable; the guardian replaces it with the key only in
the header chosen for that key, only over HTTPS and only towards that site, and forgets it at the end of the
command. If the site repeats the key in its answer, the guardian covers it; a compressed answer, where
it could not recognize the key, is blocked.

The key goes in one header, alone and whole. With the key the user says which header the site wants it in:
`Authorization` unless they write another, such as `X-Api-Key`. There the placeholder must be the whole value, or one
word and the placeholder (`Bearer …`), or the password of a `Basic` one. The guardian refuses the request when the
placeholder is in any other header, or is a piece of a longer value, and its answer names the right header, so the agent
learns where the key goes without being told in advance.

This is for services with many customers. A site keeps some headers and shows them again, such as `Idempotency-Key`
or a request id: with somebody else's credential in the request, the key left there would be theirs to read.
A key saved before the header could be chosen goes in `Authorization`, as it always did.

Limits: the agent can use the key for everything the key allows, and a site that returned it in another
form would reveal it. It does not work for keys written in the address, database passwords and
signatures computed by the program, such as those of AWS.

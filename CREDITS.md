# Credits

Dwarfshell is by Niko Zarzani, under the MIT License. It stands on the work of others. Thank you.

## Inside the app

- [ds4](https://github.com/antirez/ds4) by Salvatore Sanfilippo and the ds4.c authors, MIT. The app is a window onto its server. The icon takes after its logo; context and loops are handled the way ds4-agent does. The app contains `ds4-server` and its Metal files, built from its own repository without changes. This repository has none of its code
- [Jelly](https://madeofjelly.com) by Minwook Shin, MIT. The icons ([source](https://github.com/minwookshin/madeofjelly))

## Installed separately, not included

- [Mistral 5 Nano](https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview), 2026 - Mistral, [Mistral 5 Ecosystem Open-Weight License](https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview/blob/main/LICENSE.md). The model, in the [version converted for ds4](https://huggingface.co/antirez/mistral-5-nano-gguf)
- [Lima](https://github.com/lima-vm/lima), Apache 2.0. Runs the virtual machine
- [Ubuntu](https://ubuntu.com) by Canonical. The system of the virtual machine and of the workshops
- [Workshop](https://github.com/canonical/workshop) by Canonical, GPL 3.0. One isolated environment for each project
- [LXD](https://github.com/canonical/lxd) by Canonical, AGPL 3.0. The containers under Workshop
- [mitmproxy](https://github.com/mitmproxy/mitmproxy), MIT. The base of the guardian that controls the sites
- [HaGeZi's Threat Intelligence Feeds](https://github.com/hagezi/dns-blocklists), GPL 3.0. The list of dangerous sites, downloaded by the virtual machine

Names and trademarks belong to their owners. None of these projects endorses Dwarfshell.

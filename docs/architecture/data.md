# Where the data is

| Data | Where | Can the agent see it? |
| --- | --- | --- |
| Chats | Mac, `~/Library/Application Support/Dwarfshell` | Only the current chat |
| Project files | VM, `~/projects/NAME` | Yes, only of its own project |
| Allowed sites | VM, `/var/lib/ds4-proxy/projects.json` | No |
| Blocked sites and the public list | VM, `/var/lib/ds4-proxy/blocked.json` and `dangerous.txt` | No |
| Copies of the files | VM, `~/copies/NAME` | No |
| Light projects: files | Mac, the folder you chose | Yes, all of it |
| Light projects: copies, sites, log of web accesses | Mac, `Light` in the data folder | No |
| Light projects: caches of the programs | Mac, `~/Library/Caches/Dwarfshell/Light/NAME` | Yes, only of its own project |
| Repository, with Git's copy | Mac, `Repositories` in the data folder | Only the code |
| Keys | The Mac's Keychain | No, only a placeholder |
| Doors: tokens | The Mac's Keychain | No |
| Project choices, and how often you allowed a site once | Mac, app preferences | No |
| Paired iPhones: names, public keys and the secret of each connection | Mac, `phones.json` in the data folder, readable only by the user | No |
| What the iPhones did, without texts | Mac, `phones-log.json` in the data folder, the latest 200 | No |
| Log of web accesses | VM, `/var/lib/ds4-proxy/log/NAME.jsonl`, about 10 MB per project at most | No |

The log contains time, site, page address and outcome, of blocked requests too.

A VM prepared by version 0.1 had Italian names. `workshop/migrate.sh` carries everything over the first
time a project is used. There, `~/projects` is a link to the old folder, because a workshop belongs to
the path where it was created.

## The data folder

Everything is in `~/Library/Application Support/Dwarfshell`, readable only by the user but not encrypted.
`Model` holds the downloaded model, which backups skip. `Lima` holds the Lima that the app installed: the virtual machine is not
there, but in `~/.lima`. `Cache` contains text of the chats and can be deleted while the app is closed. Deleting a chat does not
empty the cache.

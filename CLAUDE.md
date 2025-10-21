- use `docker compose ...`, not `docker-compose`
- you run in WSL 2 Ubuntu virtual machine, which runs on Windows 11 host
- Don't use `git add -A`, carefully add/stage only changes that you want to commit, verify what you're going to commit after adding, and only then commit with sensible message adhering to git best practices
- To commit removal of files in git (before or after you remove them locally), you need to use `git rm`


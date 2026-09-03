# Gallery-DL Wrappers
These are scripts for those who want to keep and manage their local gallery collection.


# Features
- Download metadata from the websites using Gallery-DL
- Add said metadata to a sqlite database
- Download the files using Gallery-DL and the data from the database
- Rename folder/files using DB data
- Add galleries to favorites so that you can filter them through SQL queries
- Filter duplicate galleries within DB


# Requirements
- Powershell 7
- PSSQLite and PSWriteColor modules for Powershell 7 (Script will attempt to install them automatically)
- Gallery-DL


# Usage
1. Edit the (config) files for the site you want with your preferences/paths
2. Run the script for the site you want (e.g. Hitomi.ps1)
3. Fetch the gallery metadata
4. Add the metadata to the DB
5. Then download the galleries through SQL queries


# Supported websites
- Hitomi.la
- E/Ex-Hentai
- Pixiv
- HentaiEnvy (why? Because E/Ex-Hentai download sucks and this site seems to mirror them)

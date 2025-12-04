# --- User-configurable variables ---


# Variables for Invoke-GalleryDL.
$DirectoryArgument = 'directory=["{category}", "{artist} ({date:%Y-%m-%d}) ({gallery_id}) {title} ({language})"]'
# $DirectoryArgument = '{artist} ({date:%Y-%m-%d}) ({gallery_id}) {title} ({language})'
$FilenameArgument = '{artist} ({date:%Y-%m-%d}) ({gallery_id}) {title} ({language}) ({num} of {count}).{extension}'

$DatabasePath = Join-Path -Path $PSScriptRoot -ChildPath "Hitomi.sqlite3"
########################################################
#Label, URL, Download location, Database Location for skips, Max skips
$UrlList = @(
# ,@("huge breasts english test", "https://hitomi.la/tag/female:huge%20breasts-english.html", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20)
############## Huge
# @("huge breasts english", "https://hitomi.la/tag/female:huge%20breasts-english.html", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

# @("huge breasts japanese", "https://hitomi.la/tag/female:huge%20breasts-japanese.html", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

# @("huge breasts korean", "https://hitomi.la/tag/female:huge%20breasts-korean.html", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

# @("huge breasts chinese", "https://hitomi.la/tag/female:huge%20breasts-chinese.html", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),
############## Gigantic
# @("gigantic breasts english", "https://hitomi.la/search.html?female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Aenglish", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

# @("gigantic breasts japanese", "https://hitomi.la/search.html?female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Ajapanese", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

# @("gigantic breasts korean", "https://hitomi.la/search.html?female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Akorean", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

# @("gigantic breasts chinese", "https://hitomi.la/search.html?female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Achinese", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),,
############## Big
# @("big breasts english", "https://hitomi.la/search.html?female%3Abig_breasts%20-female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Aenglish", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

@("big breasts japanese", "https://hitomi.la/search.html?female%3Abig_breasts%20-female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Ajapanese", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

# @("big breasts korean", "https://hitomi.la/search.html?female%3Abig_breasts%20-female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Akorean", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20),

@("big breasts chinese", "https://hitomi.la/search.html?female%3Abig_breasts%20-female%3Agigantic_breasts%20-female%3Ahuge_breasts%20language%3Achinese", "F:\Temp\Downloads\Hitomi", "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3", 20)
######################################################################
)
######################################################################
# Variables for Import-GalleryInfo.ps1
#this is list directories that Import-GalleryInfo will scan for .json files to add the metadata to the database
#1 = path, 2 = label that will be used when creating the 7z archive
$DirectoryPaths = @(
    # ,"F:\Temp\Downloads\Hitomi"
     # @("F:\Temp\Downloads\Hitomi\gigantic breasts chinese", "gigantic breasts chinese"),
	 # @("F:\Temp\Downloads\Hitomi\gigantic breasts english", "gigantic breasts english"),
	 # @("F:\Temp\Downloads\Hitomi\gigantic breasts japanese", "gigantic breasts japanese")
	 @("F:\Temp\Downloads\Hitomi\huge breasts chinese", "huge breasts chinese"),
	 @("F:\Temp\Downloads\Hitomi\huge breasts english", "huge breasts english"),
	 @("F:\Temp\Downloads\Hitomi\huge breasts japanese", "huge breasts japanese"),
	 @("F:\Temp\Downloads\Hitomi\huge breasts korean", "huge breasts korean"),
	 @("F:\Temp\Downloads\Hitomi\big breasts english", "big breasts english"),
	 @("F:\Temp\Downloads\Hitomi\big breasts korean", "big breasts korean")
)

#this is temp directory the metadata .json files will be moved to during the execution of Import-GalleryInfo
$MetadataDir = "F:\Temp\Downloads\Hitomi\Processed Metadata"
######################################################################
# Variables for Download-Gallery.ps1
$DownloadPath = "F:\Temp\Downloads\Hitomi"
$ArchiveFilePath = "F:\Temp\Downloads\Hitomi\HitomiMetadata.sqlite3"
$MaxSkips = 20
$GalleryDlConfigLocation = "$PSScriptRoot\GalleryDL.json"
$GalleryDLPath = "F:\Temp\gallery-dl.exe"
######################################################################
# Variables for Mark-Favorites.ps1
$FavoriteDirectories = @(
    "F:\Temp\Favorites" # Example: Add paths to your favorite gallery directories here
)
######################################################################



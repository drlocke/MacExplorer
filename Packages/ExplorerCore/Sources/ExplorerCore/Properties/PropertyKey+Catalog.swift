// Generated from docs/plan/appendix-c-properties.md §C.1 (property table). The descriptions
// (titles, value types, sources, buckets) live in PropertyCatalog. Keep in sync with the appendix.

public extension PropertyKey {
    /// Name
    static let name = PropertyKey("name")
    /// Filename
    static let fileName = PropertyKey("fileName")
    /// File extension
    static let `extension` = PropertyKey("extension")
    /// Type (title variant "Item type" in Trash and in PD File)
    static let type = PropertyKey("type")
    /// Kind
    static let kind = PropertyKey("kind")
    /// Perceived type
    static let perceivedType = PropertyKey("perceivedType")
    /// Content type
    static let contentType = PropertyKey("contentType")
    /// Uniform Type Identifier (Mac)
    static let uti = PropertyKey("uti")
    /// Size
    static let size = PropertyKey("size")
    /// Size on disk (Mac column; Windows shows it only in Properties)
    static let sizeOnDisk = PropertyKey("sizeOnDisk")
    /// Date modified
    static let dateModified = PropertyKey("dateModified")
    /// Date created
    static let dateCreated = PropertyKey("dateCreated")
    /// Date accessed
    static let dateAccessed = PropertyKey("dateAccessed")
    /// Date added (Mac)
    static let dateAdded = PropertyKey("dateAdded")
    /// Date last opened (Mac)
    static let dateLastOpened = PropertyKey("dateLastOpened")
    /// Date attributes changed (Mac)
    static let dateAttributesChanged = PropertyKey("dateAttributesChanged")
    /// Date
    static let date = PropertyKey("date")
    /// Items (Mac)
    static let itemCount = PropertyKey("itemCount")
    /// Folder
    static let folder = PropertyKey("folder")
    /// Folder name
    static let folderName = PropertyKey("folderName")
    /// Folder path (title variant "Location" in the details pane and PG)
    static let folderPath = PropertyKey("folderPath")
    /// Path
    static let path = PropertyKey("path")
    /// Location
    static let location = PropertyKey("location")
    /// Computer
    static let computer = PropertyKey("computer")
    /// Attributes
    static let attributes = PropertyKey("attributes")
    /// Owner
    static let owner = PropertyKey("owner")
    /// Group (Mac)
    static let group = PropertyKey("group")
    /// Permissions (Mac)
    static let permissions = PropertyKey("permissions")
    /// Link target
    static let linkTarget = PropertyKey("linkTarget")
    /// Link status
    static let linkStatus = PropertyKey("linkStatus")
    /// Hard links (Mac)
    static let hardLinkCount = PropertyKey("hardLinkCount")
    /// URL
    static let url = PropertyKey("url")
    /// Where from (Mac)
    static let whereFrom = PropertyKey("whereFrom")
    /// Date downloaded (Mac)
    static let dateDownloaded = PropertyKey("dateDownloaded")
    /// Times opened (Mac)
    static let useCount = PropertyKey("useCount")
    /// Title
    static let title = PropertyKey("title")
    /// Subject
    static let subject = PropertyKey("subject")
    /// Rating
    static let rating = PropertyKey("rating")
    /// Tags
    static let tags = PropertyKey("tags")
    /// Keywords
    static let keywords = PropertyKey("keywords")
    /// Categories
    static let categories = PropertyKey("categories")
    /// Comments
    static let comments = PropertyKey("comments")
    /// Authors
    static let authors = PropertyKey("authors")
    /// Last saved by
    static let lastSavedBy = PropertyKey("lastSavedBy")
    /// Revision number
    static let revisionNumber = PropertyKey("revisionNumber")
    /// Version (title variant "Version number" in PD Orig)
    static let version = PropertyKey("version")
    /// Program name
    static let programName = PropertyKey("programName")
    /// Company
    static let company = PropertyKey("company")
    /// Manager
    static let manager = PropertyKey("manager")
    /// Content created
    static let contentCreated = PropertyKey("contentCreated")
    /// Date last saved
    static let dateLastSaved = PropertyKey("dateLastSaved")
    /// Last printed
    static let lastPrinted = PropertyKey("lastPrinted")
    /// Total editing time
    static let totalEditingTime = PropertyKey("totalEditingTime")
    /// Copyright
    static let copyright = PropertyKey("copyright")
    /// Content status
    static let contentStatus = PropertyKey("contentStatus")
    /// Language
    static let language = PropertyKey("language")
    /// Pages
    static let pages = PropertyKey("pages")
    /// Word count
    static let wordCount = PropertyKey("wordCount")
    /// Character count
    static let characterCount = PropertyKey("characterCount")
    /// Line count
    static let lineCount = PropertyKey("lineCount")
    /// Paragraph count
    static let paragraphCount = PropertyKey("paragraphCount")
    /// Template
    static let template = PropertyKey("template")
    /// Slide count
    static let slideCount = PropertyKey("slideCount")
    /// Hidden slide count
    static let hiddenSlideCount = PropertyKey("hiddenSlideCount")
    /// Note count
    static let noteCount = PropertyKey("noteCount")
    /// Multimedia clip count
    static let multimediaClipCount = PropertyKey("multimediaClipCount")
    /// Presentation format
    static let presentationFormat = PropertyKey("presentationFormat")
    /// Scale
    static let scale = PropertyKey("scale")
    /// Links dirty
    static let linksDirty = PropertyKey("linksDirty")
    /// Encoding (Mac)
    static let encoding = PropertyKey("encoding")
    /// Dimensions
    static let dimensions = PropertyKey("dimensions")
    /// Width
    static let width = PropertyKey("width")
    /// Height
    static let height = PropertyKey("height")
    /// Horizontal resolution
    static let horizontalResolution = PropertyKey("horizontalResolution")
    /// Vertical resolution
    static let verticalResolution = PropertyKey("verticalResolution")
    /// Bit depth
    static let bitDepth = PropertyKey("bitDepth")
    /// Color representation
    static let colorRepresentation = PropertyKey("colorRepresentation")
    /// Compression
    static let compression = PropertyKey("compression")
    /// Resolution unit
    static let resolutionUnit = PropertyKey("resolutionUnit")
    /// Compressed bits/pixel
    static let compressedBitsPerPixel = PropertyKey("compressedBitsPerPixel")
    /// Orientation
    static let orientation = PropertyKey("orientation")
    /// Image ID
    static let imageID = PropertyKey("imageID")
    /// Date taken
    static let dateTaken = PropertyKey("dateTaken")
    /// Camera maker
    static let cameraMaker = PropertyKey("cameraMaker")
    /// Camera model
    static let cameraModel = PropertyKey("cameraModel")
    /// F-stop
    static let fStop = PropertyKey("fStop")
    /// Exposure time
    static let exposureTime = PropertyKey("exposureTime")
    /// ISO speed
    static let isoSpeed = PropertyKey("isoSpeed")
    /// Exposure bias
    static let exposureBias = PropertyKey("exposureBias")
    /// Focal length
    static let focalLength = PropertyKey("focalLength")
    /// 35mm focal length
    static let focalLength35mm = PropertyKey("focalLength35mm")
    /// Max aperture
    static let maxAperture = PropertyKey("maxAperture")
    /// Metering mode
    static let meteringMode = PropertyKey("meteringMode")
    /// Subject distance
    static let subjectDistance = PropertyKey("subjectDistance")
    /// Flash mode
    static let flashMode = PropertyKey("flashMode")
    /// Flash energy
    static let flashEnergy = PropertyKey("flashEnergy")
    /// Lens maker
    static let lensMaker = PropertyKey("lensMaker")
    /// Lens model
    static let lensModel = PropertyKey("lensModel")
    /// Camera serial number
    static let cameraSerialNumber = PropertyKey("cameraSerialNumber")
    /// Contrast
    static let contrast = PropertyKey("contrast")
    /// Brightness
    static let brightness = PropertyKey("brightness")
    /// Light source
    static let lightSource = PropertyKey("lightSource")
    /// Exposure program
    static let exposureProgram = PropertyKey("exposureProgram")
    /// Saturation
    static let saturation = PropertyKey("saturation")
    /// Sharpness
    static let sharpness = PropertyKey("sharpness")
    /// White balance
    static let whiteBalance = PropertyKey("whiteBalance")
    /// Photometric interpretation
    static let photometricInterpretation = PropertyKey("photometricInterpretation")
    /// Digital zoom
    static let digitalZoom = PropertyKey("digitalZoom")
    /// EXIF version
    static let exifVersion = PropertyKey("exifVersion")
    /// Latitude
    static let latitude = PropertyKey("latitude")
    /// Longitude
    static let longitude = PropertyKey("longitude")
    /// Altitude
    static let altitude = PropertyKey("altitude")
    /// Contributing artists
    static let artist = PropertyKey("artist")
    /// Album artist
    static let albumArtist = PropertyKey("albumArtist")
    /// Album
    static let album = PropertyKey("album")
    /// Year
    static let year = PropertyKey("year")
    /// #
    static let track = PropertyKey("track")
    /// Genre
    static let genre = PropertyKey("genre")
    /// Composers
    static let composer = PropertyKey("composer")
    /// Conductors
    static let conductors = PropertyKey("conductors")
    /// Length
    static let duration = PropertyKey("duration")
    /// Bit rate
    static let bitRate = PropertyKey("bitRate")
    /// Audio sample rate
    static let sampleRate = PropertyKey("sampleRate")
    /// Channels
    static let channels = PropertyKey("channels")
    /// Audio sample size
    static let audioSampleSize = PropertyKey("audioSampleSize")
    /// Audio format
    static let audioFormat = PropertyKey("audioFormat")
    /// Encoded by
    static let encodedBy = PropertyKey("encodedBy")
    /// Publisher
    static let publisher = PropertyKey("publisher")
    /// Author URL
    static let authorURL = PropertyKey("authorURL")
    /// Mood
    static let mood = PropertyKey("mood")
    /// Beats-per-minute
    static let beatsPerMinute = PropertyKey("beatsPerMinute")
    /// Initial key
    static let initialKey = PropertyKey("initialKey")
    /// Part of set
    static let partOfSet = PropertyKey("partOfSet")
    /// Part of a compilation
    static let partOfCompilation = PropertyKey("partOfCompilation")
    /// Protected
    static let isProtected = PropertyKey("isProtected")
    /// Group description
    static let groupDescription = PropertyKey("groupDescription")
    /// Subtitle
    static let subtitle = PropertyKey("subtitle")
    /// Date released
    static let dateReleased = PropertyKey("dateReleased")
    /// Lyrics
    static let lyrics = PropertyKey("lyrics")
    /// Parental rating
    static let parentalRating = PropertyKey("parentalRating")
    /// Frame width
    static let frameWidth = PropertyKey("frameWidth")
    /// Frame height
    static let frameHeight = PropertyKey("frameHeight")
    /// Frame rate
    static let frameRate = PropertyKey("frameRate")
    /// Data rate
    static let dataRate = PropertyKey("dataRate")
    /// Total bitrate
    static let totalBitrate = PropertyKey("totalBitrate")
    /// Video compression
    static let videoCompression = PropertyKey("videoCompression")
    /// Video orientation
    static let videoOrientation = PropertyKey("videoOrientation")
    /// Director
    static let director = PropertyKey("director")
    /// Producers
    static let producers = PropertyKey("producers")
    /// Media created
    static let mediaCreated = PropertyKey("mediaCreated")
    /// Codecs (Mac)
    static let codecs = PropertyKey("codecs")
    /// File version
    static let fileVersion = PropertyKey("fileVersion")
    /// Product version
    static let productVersion = PropertyKey("productVersion")
    /// Product name
    static let productName = PropertyKey("productName")
    /// File description
    static let fileDescription = PropertyKey("fileDescription")
    /// Architecture (Mac)
    static let architecture = PropertyKey("architecture")
    /// From
    static let from = PropertyKey("from")
    /// To
    static let to = PropertyKey("to")
    /// CC
    static let cc = PropertyKey("cc")
    /// Date sent
    static let dateSent = PropertyKey("dateSent")
    /// Date received
    static let dateReceived = PropertyKey("dateReceived")
    /// Has attachments
    static let hasAttachments = PropertyKey("hasAttachments")
    /// Status
    static let cloudStatus = PropertyKey("cloudStatus")
    /// Availability status
    static let availabilityStatus = PropertyKey("availabilityStatus")
    /// Sharing status (Windows "Shared" is the same property)
    static let sharingStatus = PropertyKey("sharingStatus")
    /// Shared by (Mac)
    static let sharedBy = PropertyKey("sharedBy")
    /// Last edited by (Mac)
    static let lastEditedBy = PropertyKey("lastEditedBy")
    /// Git status
    static let gitStatus = PropertyKey("gitStatus")
    /// Last commit message
    static let gitLastCommitMessage = PropertyKey("gitLastCommitMessage")
    /// Last commit author
    static let gitLastCommitAuthor = PropertyKey("gitLastCommitAuthor")
    /// Last commit date
    static let gitLastCommitDate = PropertyKey("gitLastCommitDate")
    /// Branch (Mac)
    static let gitBranch = PropertyKey("gitBranch")
    /// Total Size
    static let totalSize = PropertyKey("totalSize")
    /// Free Space
    static let freeSpace = PropertyKey("freeSpace")
    /// % Full
    static let percentFull = PropertyKey("percentFull")
    /// File system
    static let fileSystem = PropertyKey("fileSystem")
    /// Encryption status
    static let encryptionStatus = PropertyKey("encryptionStatus")
    /// Read-only (Mac)
    static let isReadOnly = PropertyKey("isReadOnly")
    /// Mount point (Mac)
    static let mountPoint = PropertyKey("mountPoint")
    /// Device (Mac)
    static let device = PropertyKey("device")
    /// Protocol (Mac)
    static let `protocol` = PropertyKey("protocol")
    /// Volume UUID (Mac)
    static let volumeUUID = PropertyKey("volumeUUID")
    /// Purgeable (Mac)
    static let purgeableSpace = PropertyKey("purgeableSpace")
    /// (group key, not a column)
    static let thisMacGroup = PropertyKey("thisMacGroup")
    /// Original Location
    static let originalLocation = PropertyKey("originalLocation")
    /// Date Deleted
    static let dateDeleted = PropertyKey("dateDeleted")
    /// Search ranking
    static let searchRank = PropertyKey("searchRank")
    /// Compressed size
    static let compressedSize = PropertyKey("compressedSize")
    /// Ratio
    static let compressionRatio = PropertyKey("compressionRatio")
    /// Password protected
    static let passwordProtected = PropertyKey("passwordProtected")
    /// Method
    static let compressionMethod = PropertyKey("compressionMethod")
    /// Category
    static let networkCategory = PropertyKey("networkCategory")
    /// Workgroup
    static let workgroup = PropertyKey("workgroup")
    /// Network location
    static let networkLocation = PropertyKey("networkLocation")
    /// Discovery method
    static let discoveryMethod = PropertyKey("discoveryMethod")
    /// IP address (Mac)
    static let ipAddress = PropertyKey("ipAddress")
    /// Model (Mac)
    static let model = PropertyKey("model")
    /// Services (Mac)
    static let services = PropertyKey("services")
    /// Library location
    static let libraryLocation = PropertyKey("libraryLocation")
}

// Properties that MacExplorer features define outside the Appendix C table
// (PropertyCatalog+Supplementary).

public extension PropertyKey {
    /// Colour of a tag in the All Tags folder (MAC-G020)
    static let tagColor = PropertyKey("tagColor")
    /// Space an item takes on the disk, contents included (DEV-206)
    static let storageSize = PropertyKey("storageSize")
    /// Share of an item in the space of its folder (DEV-206)
    static let storageShare = PropertyKey("storageShare")
    /// Group of files with the same contents (DEV-208)
    static let duplicateGroup = PropertyKey("duplicateGroup")
    /// Whether a duplicate is kept (DEV-209)
    static let duplicateStatus = PropertyKey("duplicateStatus")
}

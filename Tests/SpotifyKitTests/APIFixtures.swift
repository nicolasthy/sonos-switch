enum APIFixtures {
    static let devicesMacOnly = """
    {
      "devices" : [ {
        "id" : "5ab2a02f06ca58264b2f647d83604f560f741bb7",
        "is_active" : false,
        "is_private_session" : false,
        "is_restricted" : false,
        "name" : "HH5CYWVCKV",
        "supports_volume" : true,
        "type" : "Computer",
        "volume_percent" : 100
      } ]
    }
    """

    static let devicesMacAndSonos = """
    {
      "devices" : [ {
        "id" : "5ab2a02f06ca58264b2f647d83604f560f741bb7",
        "is_active" : true,
        "is_private_session" : false,
        "is_restricted" : false,
        "name" : "HH5CYWVCKV",
        "supports_volume" : true,
        "type" : "Computer",
        "volume_percent" : 100
      }, {
        "id" : "c0ffee00000000000000000000000000000000aa",
        "is_active" : false,
        "is_private_session" : false,
        "is_restricted" : false,
        "name" : "Séjour",
        "supports_volume" : true,
        "type" : "Speaker",
        "volume_percent" : null
      }, {
        "id" : "unknown-shape",
        "name" : "broken"
      } ]
    }
    """

    static let devicesEmpty = #"{"devices":[]}"#

    static let playerPlayingTrack = """
    {
      "device" : {
        "id" : "5ab2a02f06ca58264b2f647d83604f560f741bb7",
        "is_active" : true,
        "is_private_session" : false,
        "is_restricted" : false,
        "name" : "HH5CYWVCKV",
        "supports_volume" : true,
        "type" : "Computer",
        "volume_percent" : 100
      },
      "shuffle_state" : false,
      "smart_shuffle" : false,
      "repeat_state" : "off",
      "timestamp" : 1765000000000,
      "context" : {
        "external_urls" : { "spotify" : "https://open.spotify.com/album/5Z9iiGl2FcIfa3BMiv6OIw" },
        "href" : "https://api.spotify.com/v1/albums/5Z9iiGl2FcIfa3BMiv6OIw",
        "type" : "album",
        "uri" : "spotify:album:5Z9iiGl2FcIfa3BMiv6OIw"
      },
      "progress_ms" : 61234,
      "item" : {
        "album" : { "album_type" : "album", "id" : "5Z9iiGl2FcIfa3BMiv6OIw", "name" : "Whenever You Need Somebody", "type" : "album", "uri" : "spotify:album:5Z9iiGl2FcIfa3BMiv6OIw" },
        "artists" : [ { "id" : "0gxyHStUsqpMadRV0Di1Qt", "name" : "Rick Astley", "type" : "artist", "uri" : "spotify:artist:0gxyHStUsqpMadRV0Di1Qt" } ],
        "duration_ms" : 213573,
        "id" : "4cOdK2wGLETKBW3PvgPWqT",
        "name" : "Never Gonna Give You Up",
        "type" : "track",
        "uri" : "spotify:track:4cOdK2wGLETKBW3PvgPWqT"
      },
      "currently_playing_type" : "track",
      "actions" : { "disallows" : { "resuming" : true } },
      "is_playing" : true
    }
    """

    static let playerPausedTrackNoContext = """
    {
      "device" : { "id" : "c0ffee00000000000000000000000000000000aa", "is_active" : true, "is_private_session" : false, "is_restricted" : false, "name" : "Séjour", "supports_volume" : true, "type" : "Speaker", "volume_percent" : 25 },
      "shuffle_state" : true,
      "repeat_state" : "context",
      "timestamp" : 1765000000000,
      "context" : null,
      "progress_ms" : 5000,
      "item" : {
        "artists" : [ { "name" : "Rick Astley" }, { "name" : "Guest" } ],
        "duration_ms" : 213573,
        "name" : "Never Gonna Give You Up",
        "type" : "track",
        "uri" : "spotify:track:4cOdK2wGLETKBW3PvgPWqT"
      },
      "currently_playing_type" : "track",
      "is_playing" : false
    }
    """

    static let playerEpisode = """
    {
      "device" : { "id" : "5ab2a02f06ca58264b2f647d83604f560f741bb7", "is_active" : true, "is_private_session" : false, "is_restricted" : false, "name" : "HH5CYWVCKV", "supports_volume" : true, "type" : "Computer", "volume_percent" : 100 },
      "shuffle_state" : false,
      "repeat_state" : "off",
      "context" : { "type" : "show", "uri" : "spotify:show:abc" },
      "progress_ms" : 120000,
      "item" : {
        "duration_ms" : 5041502,
        "explicit" : false,
        "id" : "1OTDCxL6VULehSqD0pMy6P",
        "name" : "ARRÊTEZ D’ÊTRE GENTIL, SOYEZ VRAI, MAIS SANS VIOLENCE !",
        "type" : "episode",
        "uri" : "spotify:episode:1OTDCxL6VULehSqD0pMy6P",
        "show" : { "name" : "Show", "publisher" : "Publisher" }
      },
      "currently_playing_type" : "episode",
      "is_playing" : true
    }
    """

    static let playerNullItem = """
    {
      "device" : { "id" : "5ab2a02f06ca58264b2f647d83604f560f741bb7", "is_active" : true, "is_private_session" : false, "is_restricted" : false, "name" : "HH5CYWVCKV", "supports_volume" : true, "type" : "Computer", "volume_percent" : 100 },
      "shuffle_state" : false,
      "repeat_state" : "off",
      "progress_ms" : null,
      "item" : null,
      "currently_playing_type" : "unknown",
      "is_playing" : false
    }
    """

    static let playerRestrictedSonos = """
    {
      "device": {
        "id": null,
        "is_active": true,
        "is_private_session": false,
        "is_restricted": true,
        "name": "Fake Room",
        "supports_volume": true,
        "type": "Speaker",
        "volume_percent": 0
      },
      "shuffle_state": false,
      "smart_shuffle": false,
      "repeat_state": "off",
      "is_playing": false,
      "timestamp": 1765000000000,
      "context": {
        "external_urls": {
          "spotify": "https://example.invalid/open"
        },
        "href": "https://example.invalid/href",
        "type": "playlist",
        "uri": "spotify:playlist:FAKEPLAYLIST00000000"
      },
      "progress_ms": 89783,
      "item": {
        "album": {
          "album_type": "single",
          "artists": [
            {
              "external_urls": {
                "spotify": "https://example.invalid/open"
              },
              "href": "https://example.invalid/href",
              "id": "fake-id",
              "name": "fake-name",
              "type": "artist",
              "uri": "spotify:artist:FAKEARTIST0000000000"
            }
          ],
          "external_urls": {
            "spotify": "https://example.invalid/open"
          },
          "href": "https://example.invalid/href",
          "id": "fake-id",
          "images": [
            {
              "height": 640,
              "url": "https://example.invalid/cover.jpg",
              "width": 640
            }
          ],
          "name": "fake-name",
          "release_date": "2000-01-01",
          "release_date_precision": "day",
          "total_tracks": 2,
          "type": "album",
          "uri": "spotify:album:FAKEALBUM0000000000AA"
        },
        "artists": [
          {
            "external_urls": {
              "spotify": "https://example.invalid/open"
            },
            "href": "https://example.invalid/href",
            "id": "fake-id",
            "name": "Fake Artist",
            "type": "artist",
            "uri": "spotify:artist:FAKEARTIST0000000000"
          }
        ],
        "disc_number": 1,
        "duration_ms": 190538,
        "explicit": false,
        "external_urls": {
          "spotify": "https://example.invalid/open"
        },
        "href": "https://example.invalid/href",
        "id": "fake-id",
        "is_local": false,
        "name": "Fake Track",
        "preview_url": null,
        "track_number": 1,
        "type": "track",
        "uri": "spotify:track:FAKETRACK0000000000AA"
      },
      "currently_playing_type": "track",
      "actions": {
        "disallows": {
          "pausing": true,
          "skipping_prev": true
        }
      }
    }
    """

    static let noActiveDevice = #"{"error":{"status":404,"message":"Player command failed: No active device found","reason":"NO_ACTIVE_DEVICE"}}"#
    static let premiumRequired = #"{"error":{"status":403,"message":"Player command failed: Premium required","reason":"PREMIUM_REQUIRED"}}"#
}

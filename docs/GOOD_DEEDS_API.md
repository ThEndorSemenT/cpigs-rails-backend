# Good Deeds API

The daily good deed shown on the site. Managed in the back-office (`/admin/good_deeds`).

## `GET /api/v1/good_deeds?lang=pt`

No auth. Published deeds dated today or earlier (Europe/Lisbon), oldest first. Not paginated.

`lang` is `pt` or `en`; anything else, or nothing, means `pt`. A deed with no text in that
language returns the other one, so `text` is never empty.

```jsonc
{
  "good_deeds": [
    {
      "date": "2026-12-10",     // one deed per day
      "text": "Faz uma…",       // in the requested language, as posted, hashtags included
      "post_url": "https://x.com/…",  // nullable
      "image_url": "https://…/2026-12-10.webp" // WebP, at most 1200px, publicly cacheable
    }
  ]
}
```

## Pictures

- JPEG, PNG or WebP up to 10 MB. Stored as WebP, at most 1200px on the longest side, quality 80.
- Metadata (including GPS) is removed and the original upload is **not** kept.
- Stored on the server's disk; see "Uploaded files" in `docs/DEPLOYMENT.md`.

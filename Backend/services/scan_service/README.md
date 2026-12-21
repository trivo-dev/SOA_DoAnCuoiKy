# Scan/OCR service

`scan-service` accepts a receipt ID, verifies ownership through `receipt-service`, and queues OCR. `scan-worker` reads the verified file from the read-only `receipt-media` volume, runs one Vietnamese/English Tesseract pass, extracts only the payable total in integer VND, and publishes `scan.completed` or `scan.failed` through the outbox. Other expense fields remain manual in the app.

## API

- `POST /api/scans/` with `{"receipt_id": 123}` returns `202` and a queued job.
- `GET /api/scans/{id}/` returns job status and parsed fields. Jobs are scoped to the signed-in user.
- `POST /api/scans/{id}/feedback/` accepts only a corrected integer `total_amount`.

## Local Docker

From the repository root, rebuild/start only the Scan containers with:

```powershell
docker compose up -d --build scan-service scan-relay scan-worker
```

Tesseract and its language data are installed in the worker image; scans do not download or retain model files. The worker preprocesses images in memory, caps the longest dimension at 2,400 pixels, runs one OCR process at a time, and is limited to one CPU and 768 MB RAM. The uploaded receipt itself remains in `receipt-media` so the user can keep the original bill; OCR text is not persisted.

## Accuracy measurement

Receipt images can contain names, addresses, payment details, and tax identifiers. Keep the 20-image evaluation set outside Git and use receipts approved for this purpose. Create a CSV with `image_path,expected_total`, where `image_path` is relative to the CSV or absolute and `expected_total` is the integer VND amount. Then run inside the worker image:

```powershell
docker compose run --rm -v "${PWD}/private_receipts:/dataset:ro" scan-worker python manage.py evaluate_scan_accuracy --csv /dataset/ground_truth.csv
```

The command requires 20 labeled images by default and reports exact-match accuracy for the extracted total.

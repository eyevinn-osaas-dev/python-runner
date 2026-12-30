# Python Runner

Docker container that clones a GitHub repository containing a Python web application, installs dependencies, and runs the application.

---
<div align="center">

## Quick Demo: Open Source Cloud

Run this service in the cloud with a single click.

[![Badge OSC](https://img.shields.io/badge/Try%20it%20out!-1E3A8A?style=for-the-badge&logo=data:image/svg+xml;base64,PHN2ZyB3aWR0aD0iMjQiIGhlaWdodD0iMjQiIHZpZXdCb3g9IjAgMCAyNCAyNCIgZmlsbD0ibm9uZSIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIj4KPGNpcmNsZSBjeD0iMTIiIGN5PSIxMiIgcj0iMTIiIGZpbGw9InVybCgjcGFpbnQwX2xpbmVhcl8yODIxXzMxNjcyKSIvPgo8Y2lyY2xlIGN4PSIxMiIgY3k9IjEyIiByPSI3IiBzdHJva2U9ImJsYWNrIiBzdHJva2Utd2lkdGg9IjIiLz4KPGRlZnM+CjxsaW5lYXJHcmFkaWVudCBpZD0icGFpbnQwX2xpbmVhcl8yODIxXzMxNjcyIiB4MT0iMTIiIHkxPSIwIiB4Mj0iMTIiIHkyPSIyNCIgZ3JhZGllbnRVbml0cz0idXNlclNwYWNlT25Vc2UiPgo8c3RvcCBzdG9wLWNvbG9yPSIjQzE4M0ZGIi8+CjxzdG9wIG9mZnNldD0iMSIgc3RvcC1jb2xvcj0iIzREQzlGRiIvPgo8L2xpbmVhckdyYWRpZW50Pgo8L2RlZnM+Cjwvc3ZnPgo=)](https://www.liivo.ai/service/eyevinn-python-runner.html)

</div>

---

## Usage

### From GitHub

```bash
docker run --rm \
  -e GITHUB_URL=https://github.com/<org>/<repo>/ \
  -e GITHUB_TOKEN=<token> \
  -p 8080:8080 \
  eyevinn/python-runner
```

### From S3 / MinIO

First, zip your project directory:

```bash
cd my-python-app && zip -r ../my-app.zip .
```

Upload the zip file to your S3 bucket, then run:

```bash
docker run --rm \
  -e SOURCE_URL=s3://bucket/my-app.zip \
  -e S3_ENDPOINT_URL=http://minio:9000 \
  -e AWS_ACCESS_KEY_ID=<access-key> \
  -e AWS_SECRET_ACCESS_KEY=<secret-key> \
  -p 8080:8080 \
  eyevinn/python-runner
```

## Environment Variables

| Variable | Description |
|----------|-------------|
| `GITHUB_URL` | GitHub repository URL (e.g., `https://github.com/org/repo/`) |
| `GITHUB_TOKEN` | GitHub personal access token for private repositories |
| `SOURCE_URL` | S3 URL to a zipped application (e.g., `s3://bucket/app.zip`) |
| `S3_ENDPOINT_URL` | Custom S3 endpoint URL (for MinIO or other S3-compatible services) |
| `AWS_ACCESS_KEY_ID` | AWS/S3 access key ID |
| `AWS_SECRET_ACCESS_KEY` | AWS/S3 secret access key |
| `OSC_ACCESS_TOKEN` | Access token for Eyevinn Open Source Cloud config service. When `CONFIG_SVC` is set, the runner exchanges the runner token for a 1 hour PAT at start and your app receives that PAT here. Renew it with `OSC_REFRESH_TOKEN`. If the exchange fails, the original token is kept. |
| `OSC_REFRESH_TOKEN` | Set by the runner to the original long-lived runner token (unless already set). `OSC_ACCESS_TOKEN` is the 1 hour PAT renewed with this token. Exchange it for a 1 hour token with `POST https://token.svc.<env>.osaas.io/runner-token/refresh` and body `{"token": "<OSC_REFRESH_TOKEN>"}`; the response field `token` is the new token. A parameter store key with the same name overrides it. Example: `requests.post(f"https://token.svc.{env}.osaas.io/runner-token/refresh", json={"token": os.environ["OSC_REFRESH_TOKEN"]}).json()["token"]` |
| `CONFIG_API_KEY` | Optional API key for encrypted parameter store. When set alongside `OSC_ACCESS_TOKEN` and `CONFIG_SVC`, secret parameters are decrypted before being injected as environment variables. |
| `CONFIG_SVC` | URL to config service endpoint |
| `PORT` | Port to run the application on (default: `8080`) |

## Supported Project Structures

The runner automatically detects and installs dependencies from:

- `pyproject.toml` - Modern Python packaging (PEP 517/518)
- `requirements.txt` - Traditional pip requirements file
- `setup.py` - Legacy setuptools configuration

If a `setup.sh` script is present in the repository root, it will be executed after dependency installation. For an example, see [Converting Word and Excel files to PDF](#converting-word-and-excel-files-to-pdf).

## Automatic Framework Detection

The runner automatically detects your application type and starts it with the appropriate server:

| Framework | Detection | Server Used |
|-----------|-----------|-------------|
| **FastAPI/Starlette** | `fastapi` or `starlette` in dependencies | `uvicorn` |
| **Flask** | `flask` in dependencies | `gunicorn` (if available) or `flask run` |
| **Gunicorn** | `gunicorn` in dependencies + config file | `gunicorn` with config |
| **Plain Python** | `main.py` or `app.py` present | `python main.py` |

The runner looks for the app object in common entry point files (`main.py`, `app.py`, `application.py`, `server.py`, `api.py`) and detects common patterns like `app = FastAPI()` or `app = Flask(__name__)`.

## Custom Command

You can override the auto-detection by passing a custom command:

```bash
docker run --rm \
  -e GITHUB_URL=https://github.com/<org>/<repo>/ \
  -p 8080:8080 \
  eyevinn/python-runner \
  python app.py
```

Or for a specific Flask configuration:

```bash
docker run --rm \
  -e GITHUB_URL=https://github.com/<org>/<repo>/ \
  -p 8080:8080 \
  eyevinn/python-runner \
  flask run --host=0.0.0.0 --port=8080
```

Or for Gunicorn with specific options:

```bash
docker run --rm \
  -e GITHUB_URL=https://github.com/<org>/<repo>/ \
  -p 8080:8080 \
  eyevinn/python-runner \
  gunicorn -w 4 -b 0.0.0.0:8080 main:app
```

## Converting Word and Excel files to PDF

The image does not include LibreOffice. An app can install it at start with a `setup.sh` file. [`examples/document-to-pdf`](examples/document-to-pdf) is a FastAPI app that does this: `POST /convert` takes a `.doc`, `.docx`, `.xls` or `.xlsx` file of up to 10 MB and returns a PDF.

Copy `main.py`, `requirements.txt` and `setup.sh` to the root of your own repository and create your app from that repository. Then send it a file:

```bash
curl --fail -F file=@report.docx -o report.pdf https://<your-app-url>/convert
```

Before you use it:

- LibreOffice is installed again at every container start, and the app does not answer until `setup.sh` has finished. If `setup.sh` fails or takes more than 300 seconds, the container stops.
- The install downloads packages from the Debian mirrors, so a start fails if they cannot be reached.
- The example has no authentication. Add it before you send real documents to the app.
- The app converts one file at a time, and other uploads wait their turn.
- The Carlito, Caladea and Liberation fonts have the same character widths as Calibri, Cambria, Arial, Times New Roman and Courier New. Text in other fonts can get different line and page breaks.
- LibreOffice does not lay out every document the way Microsoft Office does, so check the PDFs. A large spreadsheet becomes many pages.

We measured the example as a My App on our development environment with a 512 MiB memory limit. Your files can need more time and memory than these did.

| What | Measured |
|------|----------|
| `setup.sh` (126 MB download, 415 MB on disk) | 15 to 18 seconds |
| Small `.doc`, `.docx`, `.xls` and `.xlsx` files | under 1 second each |
| A 105 page `.docx` (6.8 MB) and a 10,000 row `.xlsx` | about 2 seconds each |
| Peak memory of the app and LibreOffice together, without file cache | about 205 MiB |

The `.doc` and `.xls` test files were saved by LibreOffice, not by Microsoft Office. No container restarted during the tests.

## Shutdown with High Availability

On Liivo Cloud My Apps with High Availability on, a pod that is removed or replaced keeps serving for about 5 seconds before your app receives SIGTERM, so that traffic can move away from it first. Your app then has 30 seconds to shut down. This applies to every start method above.

The delay is a setting on the platform's pods, so you get no delay with `docker run` or without High Availability. An app that already had High Availability on gets the setting at its next restart, rebuild or resume. Requests can still fail briefly at the moment High Availability is switched on.

## Building

```bash
docker build -t eyevinn/python-runner .
```

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## About Eyevinn Technology

[Eyevinn Technology](https://www.eyevinntechnology.se) is an independent consultant firm specialized in video and streaming. We assist companies with their streaming and cloud strategies, including architecture design and implementation.

In addition to consulting services, we offer cloud-based products like the [Eyevinn Open Source Cloud](https://www.liivo.ai/) platform - a fully managed solution to launch open-source products in AWS infrastructure.

### Contact

- **Web**: https://www.eyevinntechnology.se
- **Community**: Join our Slack community [here](https://slack.osaas.io)

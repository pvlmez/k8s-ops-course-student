Sample app for Module 4 (Reading Dockerfiles) and Lab 4.

  app.py                       tiny Python web service (standard library only)
  Dockerfile.bad               deliberately full of problems - find them
  Dockerfile.good              the same app, built well
  Dockerfile.good.dockerignore build-context allow-list used by Dockerfile.good
  secrets.env                  FAKE credentials, to show how secrets leak

Build:
  docker build -f Dockerfile.bad  -t sample:bad  .
  docker build -f Dockerfile.good -t sample:good .

Run:
  docker run -d --name good -p 8000:8000 sample:good
  curl -s localhost:8000 | jq

(This is a .txt file on purpose: the course build turns every .md under
labs/ into slides.)

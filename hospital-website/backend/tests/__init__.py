import os

# Tests must not depend on a live road router: hospital order would change
# with real traffic data. Tests that need road ranking patch it in.
os.environ.setdefault("ROAD_RANKING_ENABLED", "off")

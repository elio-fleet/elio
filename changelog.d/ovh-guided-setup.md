### Added

- **OVHcloud**: the steps to create the read-only API key are shown on the page while no key is saved, and the rights the key really has are listed after each synchronization (missing ones and those that can write stand out).
- **OVHcloud**: several resources can be attached to a server at once; services outside the fleet come first, with a link to add them; each service, IP block and disabled firewall links to its page in the OVHcloud control panel.
- **OVHcloud**: an alert when the anti-DDoS filters an attack on one of your addresses.
- **Gandi**: the expiry date of the token can be noted, and is reminded before it; each domain links to its page in the Gandi admin.

### Changed

- **OVHcloud**: one alert per kind of problem on a server (firewall off, missing reverse, wrong reverse), whatever the number of addresses.

### Fixed

- **OVHcloud**: two labels of the resources to read were cut (“service”, “AAAA” in French).

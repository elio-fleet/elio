### Fixed

- **OVHcloud network firewall**: a port could show *allowed* because of a rule for established connections or fragments only, which opens nothing; worse, a port could show *blocked* when the rule refused a single address or source port. The verdict now tells whether anyone can open a new connection, and the list of the rules shows these limits.

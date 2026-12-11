# Settings shared by dev and prod. Not secret, so they are committed.

# Backup Bedrock model. It has its own tokens per minute quota, so when the primary
# is throttled at peak, the backup usually still answers. Empty string = no backup.
# Check the Bedrock model catalog for the inference profile IDs available in your region.
fallback_model_id = "us.amazon.nova-lite-v1:0"

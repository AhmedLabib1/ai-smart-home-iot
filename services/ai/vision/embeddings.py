
"""Validate SFace templates before storage or cosine comparison."""

import numpy as np

EMBEDDING_SIZE = 128


def normalize_embedding(embedding: np.ndarray) -> np.ndarray:
    """Return a unit-length float32 template with exactly 128 finite features."""
    array = np.asarray(embedding)
    if array.shape not in {(EMBEDDING_SIZE,), (1, EMBEDDING_SIZE)}:
        raise ValueError("Expected 128 SFace features.")
    if array.dtype.kind not in "fiu" or not np.isfinite(array).all():
        raise ValueError("Embedding must contain finite real numbers.")
    vector = array.reshape(-1).astype(np.float64)
    norm = np.linalg.norm(vector)
    if not np.isfinite(norm) or norm <= 1e-12:
        raise ValueError("Embedding norm is invalid.")
    return (vector / norm).astype(np.float32)


def compare_embeddings(first: np.ndarray, second: np.ndarray) -> float:
    """Return cosine similarity between two validated SFace templates."""
    return float(np.clip(normalize_embedding(first) @ normalize_embedding(second), -1, 1))

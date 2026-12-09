export async function fetchAvatarObjectUrl(avatarEndpoint, token) {
  const response = await globalThis.fetch(`${avatarEndpoint}?t=${Date.now()}`, {
    method: 'GET',
    headers: {
      Authorization: `Bearer ${token}`
    }
  })

  if (response.status === 404) {
    return null
  }

  if (!response.ok) {
    throw new Error('Failed to load avatar')
  }

  const blob = await response.blob()
  return globalThis.URL.createObjectURL(blob)
}

export async function uploadAvatarFile(avatarEndpoint, token, file) {
  const formData = new globalThis.FormData()
  formData.append('avatar', file)

  const response = await globalThis.fetch(avatarEndpoint, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`
    },
    body: formData
  })

  const payload = await response.json().catch(() => ({}))
  if (!response.ok) {
    throw new Error(payload.error || 'Upload failed')
  }

  return payload
}

export async function deleteAvatarFile(avatarEndpoint, token) {
  const response = await globalThis.fetch(avatarEndpoint, {
    method: 'DELETE',
    headers: {
      Authorization: `Bearer ${token}`
    }
  })

  const payload = await response.json().catch(() => ({}))
  if (!response.ok) {
    throw new Error(payload.error || 'Delete failed')
  }

  return payload
}

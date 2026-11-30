import apiClient from './axios';

export const authApi = {
  login(username, password) {
    return apiClient.post('/token/', { username, password });
  },
  refreshToken(refresh) {
    return apiClient.post('/token/refresh/', { refresh });
  },
};
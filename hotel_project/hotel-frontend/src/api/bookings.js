import apiClient from './axios';

// Справочники отдаются без пагинации, но страховка на случай включения
// пагинации на сервере: принимаем и массив, и объект DRF {count, results}.
function unwrapList(payload) {
  if (Array.isArray(payload)) return payload;
  if (payload && Array.isArray(payload.results)) return payload.results;
  return [];
}

export const bookingsApi = {
  async getAll(params = {}) {
    return apiClient.get('/bookings/', { params });
  },
  getById(id) {
    return apiClient.get(`/bookings/${id}/`);
  },
  create(bookingData) {
    return apiClient.post('/bookings/', bookingData);
  },
  checkAvailability(checkIn, checkOut, roomId) {
    return apiClient.get('/bookings/check-availability/', {
      params: { check_in: checkIn, check_out: checkOut, room_id: roomId },
    });
  },
  quote(payload) {
    return apiClient.post('/bookings/quote/', payload);
  },
  confirm(id) {
    return apiClient.post(`/bookings/${id}/confirm/`);
  },
  cancel(id) {
    return apiClient.post(`/bookings/${id}/cancel/`);
  },
  complete(id) {
    return apiClient.post(`/bookings/${id}/complete/`);
  },
};

export const referenceApi = {
  async getClients() {
    const { data } = await apiClient.get('/clients/');
    return unwrapList(data);
  },
  async getRooms() {
    const { data } = await apiClient.get('/rooms/');
    return unwrapList(data);
  },
  async getServices() {
    const { data } = await apiClient.get('/services/');
    return unwrapList(data);
  },
};

export const userApi = {
  getCurrentUser() {
    return apiClient.get('/me/');
  },
};

export { unwrapList };

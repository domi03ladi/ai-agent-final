import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';

@Injectable({
  providedIn: 'root',
})
export class AiResponseService {
  private apiBaseUrl = 'http://localhost:8000';

  constructor(private http: HttpClient) {}

  generateAnswer(message: string): Observable<any> {
    return this.http.post(this.apiBaseUrl + '/generate', {'prompt' : message});
  }

  healthCheck(): Observable<any> {
    return this.http.get(this.apiBaseUrl + '/health');
  }

}
